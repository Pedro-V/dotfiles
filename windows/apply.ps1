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
  try {
    Register-ScheduledTask -TaskName 'NvidiaCacheClean' -Action $act -Trigger $trg -RunLevel Highest -Force -EA Stop | Out-Null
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
