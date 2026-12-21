#Requires -RunAsAdministrator
<#
  Windows baseline provisioning - reproducible setup for a fresh (or existing) Windows box.
  Run elevated:  powershell -ExecutionPolicy Bypass -File .\apply.ps1
  Pick modules:  .\apply.ps1 -Modules search,wsl        (default: all)
  Every module is idempotent and safe to re-run.
#>
param(
  [ValidateSet('search','wsl','debloat','nvidia','storage-sense','wsl-compact','health-check','firefox')]
  [string[]]$Modules = @('search','wsl','debloat','nvidia','storage-sense','wsl-compact','health-check','firefox')
)

# ============ EDITABLE CONFIG ============
$WslMemory = '6GB'      # WSL2 RAM cap
$WslSwap   = '2GB'
$WslNatNetwork = '172.29.144.0/20'  # outside Docker's 172.17.0.0/16 and this PC's LAN and VPN routes
$DebloatAppx = @(       # Store apps to remove + deprovision (edit freely)
  'YourPhone','CrossDevice','GamingApp','MicrosoftOfficeHub',
  'GetHelp','BingNews','BingWeather','SolitaireCollection','Clipchamp',
  'WindowsFeedbackHub','QuickAssist'
)
$StorageSenseEveryDays = 7   # Storage Sense run frequency: 1, 7 or 30 (0 = only when disk space is low)
$RecycleBinDays        = 30  # delete Recycle Bin items older than this (0 = never)
$WslCompactDistro      = 'archlinux'
# =========================================

$ErrorActionPreference = 'Continue'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path

function Step($m){ Write-Host "`n=== $m ===" -ForegroundColor Cyan }

function Invoke-Search {
  Step 'Search: disable web/Bing results in Start search'
  reg import "$here\search-no-web-results.reg" 2>&1 | Out-Null
  Get-Process SearchHost -EA SilentlyContinue | Stop-Process -Force -EA SilentlyContinue
  Write-Host "  applied (local search unaffected; run revert.reg to undo)"
}

function Invoke-Wsl {
  Step "WSL: cap memory ($WslMemory) + auto-reclaim"
  $content = @"
[wsl2]
memory=$WslMemory
swap=$WslSwap

[experimental]
autoMemoryReclaim=gradual
"@
  Set-Content -Path "$env:USERPROFILE\.wslconfig" -Value $content -Encoding ASCII
  Write-Host "  wrote $env:USERPROFILE\.wslconfig (takes effect on next 'wsl --shutdown')"
  Set-WslNatNetwork
}

# Returns the saved WSL networks in `hnsdiag list networks` output whose subnet differs from $Subnet, as
# hashtables with Id, Name and Subnet. Each network starts with a "Network : <id>" line.
function Select-StaleWslNetwork([string[]]$HnsOutput, [string]$Subnet) {
  $saved = @()
  $current = $null
  foreach ($line in $HnsOutput) {
    if ($line -match '^\s*Network\s*:\s*(\S+)') { $current = @{ Id = $Matches[1] }; $saved += $current }
    elseif ($current -and $line -match '^\s*Name\s*:\s*(.+?)\s*$') { $current.Name = $Matches[1] }
    elseif ($current -and $line -match '^\s*Subnet Address\s*:\s*(\S+)') { $current.Subnet = $Matches[1] }
  }
  $saved | Where-Object { $_.Name -like 'WSL*' -and $_.Subnet -ne $Subnet }
}

# WSL keeps its NAT range in the registry and in a saved HNS network, and reuses both at start, rewriting the
# registry from the network. A range inside Docker's default 172.17.0.0/16 makes WSL warn at every start, so
# both are reset to $WslNatNetwork. The saved network can only be deleted while no distro is running.
function Set-WslNatNetwork {
  Step "WSL: NAT network $WslNatNetwork"
  $key = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Lxss'
  $gateway = ($WslNatNetwork -replace '\.\d+/\d+$', '.1')
  $stale = @(Select-StaleWslNetwork @(hnsdiag.exe list networks 2>$null) $WslNatNetwork)
  if (-not $stale -and (Get-ItemProperty $key -EA SilentlyContinue).NatNetwork -eq $WslNatNetwork) {
    Write-Host '  already set'; return
  }
  $env:WSL_UTF8 = '1'
  $distros = @(wsl.exe --list --quiet 2>$null | ForEach-Object { "$_".Trim() } | Where-Object { $_ })
  $running = @(wsl.exe --list --running --quiet 2>$null | ForEach-Object { "$_".Trim() } | Where-Object { $distros -contains $_ })
  if ($stale -and $running) {
    Write-Host "  skipped: a distro is running; run 'wsl --shutdown', then '.\apply.ps1 -Modules wsl'" -ForegroundColor Yellow
    return
  }
  foreach ($n in $stale) {
    hnsdiag.exe delete networks $n.Id | Out-Null
    Write-Host "  deleted saved network '$($n.Name)' ($($n.Subnet))"
  }
  if (-not (Test-Path $key)) { New-Item -Path $key -Force | Out-Null }  # -Force on an existing key deletes its values
  Set-ItemProperty $key -Name NatNetwork -Value $WslNatNetwork
  Set-ItemProperty $key -Name NatGatewayIpAddress -Value $gateway
  Remove-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Lxss' -Name NatIpAddress -EA SilentlyContinue
  Write-Host "  set $WslNatNetwork (gateway $gateway); applies at the next WSL start"
}

function Invoke-Debloat {
  Step 'Debloat: remove + deprovision Store bloat'
  foreach($pat in $DebloatAppx){
    Get-AppxPackage -AllUsers -Name "*$pat*" -EA SilentlyContinue | ForEach-Object {
      try { Remove-AppxPackage -Package $_.PackageFullName -AllUsers -EA Stop; Write-Host "  removed  $($_.Name)" } catch {}
    }
    Get-AppxProvisionedPackage -Online | Where-Object { $_.DisplayName -match $pat } | ForEach-Object {
      try { Remove-AppxProvisionedPackage -Online -PackageName $_.PackageName -AllUsers -EA Stop | Out-Null; Write-Host "  deprovisioned  $($_.DisplayName)" } catch {}
    }
  }
}

function Invoke-Nvidia {
  Step 'NVIDIA: clean driver-cache hoard + schedule weekly'
  & "$here\nvidia-cache-clean.ps1"
  $act = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument "-NoProfile -ExecutionPolicy Bypass -File `"$here\nvidia-cache-clean.ps1`""
  $trg = New-ScheduledTaskTrigger -Weekly -DaysOfWeek Sunday -At 3am
  # Without these, Task Scheduler refuses to start it on battery and skips a run missed while the PC was asleep.
  $set = New-ScheduledTaskSettingsSet -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
  try {
    Register-ScheduledTask -TaskName 'NvidiaCacheClean' -Action $act -Trigger $trg -Settings $set -RunLevel Highest -Force -EA Stop | Out-Null
    Write-Host "  scheduled weekly cleanup task 'NvidiaCacheClean'"
  } catch { Write-Host "  (couldn't register scheduled task: $($_.Exception.Message))" }
}

function Invoke-StorageSense {
  Step "Storage Sense: run every $StorageSenseEveryDays days, empty Recycle Bin items older than $RecycleBinDays days"
  $key = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\StorageSense\Parameters\StoragePolicy'
  if (-not (Test-Path $key)) { New-Item -Path $key -Force | Out-Null }  # -Force on an existing key deletes its values
  $values = [ordered]@{
    '01'   = 1                       # Storage Sense on
    '04'   = 1                       # delete temporary files apps don't use
    '08'   = [int]($RecycleBinDays -gt 0)
    '256'  = $RecycleBinDays
    '2048' = $StorageSenseEveryDays
  }
  foreach ($name in $values.Keys) { Set-ItemProperty -Path $key -Name $name -Value $values[$name] -Type DWord }
  Write-Host "  set $key"
}

function Invoke-WslCompact {
  Step "WSL: compact '$WslCompactDistro' disk file every 30 days"
  $legacyTask = 'WSL monthly compact'
  if (Get-ScheduledTask -TaskName $legacyTask -EA SilentlyContinue) {
    Unregister-ScheduledTask -TaskName $legacyTask -Confirm:$false
    Write-Host "  removed old task '$legacyTask'"
  }
  $act = New-ScheduledTaskAction -Execute 'conhost.exe' -Argument "--headless powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File `"$here\wsl-compact.ps1`" -Distro $WslCompactDistro"
  $trg = New-ScheduledTaskTrigger -Daily -At 1pm
  $set = New-ScheduledTaskSettingsSet -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Minutes 30) -MultipleInstances IgnoreNew
  # Runs as the logged-on user without elevation: wsl.exe manages that user's distros.
  $usr = New-ScheduledTaskPrincipal -UserId "$env:USERDOMAIN\$env:USERNAME" -LogonType Interactive -RunLevel Limited
  try {
    Register-ScheduledTask -TaskName 'WslCompact' -Action $act -Trigger $trg -Settings $set -Principal $usr -Force -EA Stop | Out-Null
    Write-Host "  scheduled daily check 'WslCompact' (compacts when 30 days have passed and no distro is running)"
  } catch { Write-Host "  (couldn't register scheduled task: $($_.Exception.Message))" }
}

function Invoke-HealthCheck {
  Step 'Health check: weekly check of dotfiles links and maintenance tasks'
  $act = New-ScheduledTaskAction -Execute 'conhost.exe' -Argument "--headless powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File `"$here\health-check.ps1`""
  $trg = New-ScheduledTaskTrigger -Daily -At 1:30pm
  $set = New-ScheduledTaskSettingsSet -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Minutes 15) -MultipleInstances IgnoreNew
  # Runs as the logged-on user without elevation: msg.exe reaches that user's session and wsl.exe sees their distros.
  $usr = New-ScheduledTaskPrincipal -UserId "$env:USERDOMAIN\$env:USERNAME" -LogonType Interactive -RunLevel Limited
  try {
    Register-ScheduledTask -TaskName 'DotfilesHealthCheck' -Action $act -Trigger $trg -Settings $set -Principal $usr -Force -EA Stop | Out-Null
    Write-Host "  scheduled daily check 'DotfilesHealthCheck' (checks and alerts when 7 days have passed since the last check)"
  } catch { Write-Host "  (couldn't register scheduled task: $($_.Exception.Message))" }
}

function Invoke-Firefox {
  Step 'Firefox: install user.js into the default profile'
  $ini = Join-Path $env:APPDATA 'Mozilla\Firefox\profiles.ini'
  if (-not (Test-Path $ini)) { Write-Host '  Firefox profile not found - skipped'; return }
  # The [Install...] section names the profile Firefox actually opens; fall back to the Default=1 profile.
  $lines = Get-Content $ini
  $profileDir = $null; $section = ''
  foreach ($l in $lines) {
    if ($l -match '^\[(.+)\]$') { $section = $Matches[1]; continue }
    if ($section -like 'Install*' -and $l -match '^Default=(.+)$') { $profileDir = $Matches[1]; break }
  }
  if (-not $profileDir) {
    $path = $null
    foreach ($l in $lines) {
      if ($l -match '^\[') { $path = $null }
      elseif ($l -match '^Path=(.+)$') { $path = $Matches[1] }
      elseif ($l -eq 'Default=1' -and $path) { $profileDir = $path; break }
    }
  }
  if (-not $profileDir) { Write-Host '  default profile not found in profiles.ini - skipped'; return }
  $dest = Join-Path (Join-Path $env:APPDATA 'Mozilla\Firefox') ($profileDir -replace '/', '\')
  Copy-Item "$here\firefox-user.js" (Join-Path $dest 'user.js') -Force
  Write-Host "  wrote $dest\user.js (takes effect when Firefox restarts)"
}

if($Modules -contains 'search'){        Invoke-Search }
if($Modules -contains 'wsl'){           Invoke-Wsl }
if($Modules -contains 'debloat'){       Invoke-Debloat }
if($Modules -contains 'nvidia'){        Invoke-Nvidia }
if($Modules -contains 'storage-sense'){ Invoke-StorageSense }
if($Modules -contains 'wsl-compact'){   Invoke-WslCompact }
if($Modules -contains 'health-check'){  Invoke-HealthCheck }
if($Modules -contains 'firefox'){       Invoke-Firefox }

Write-Host "`nBaseline applied. Some changes (WSL, search) take full effect after a reboot." -ForegroundColor Green
