# Deletes NVIDIA App driver packages for drivers that are already installed or superseded.
# The NVIDIA App keeps every driver it downloads, both the packed installer (ota-artifacts\<channel>\<id>)
# and an unpacked copy (ota-artifacts\<channel>\post-processing\<id>, about 3 GB each), and never removes them.
# A package is kept only while its version is newer than the installed driver: that is an update that has
# been downloaded but not installed yet. Packages whose version cannot be read are left alone.
# Channels: grd = Game Ready, crd = Studio.
# Run standalone (add -WhatIf to preview), or let apply.ps1 register it as a weekly scheduled task.
# Log: %LOCALAPPDATA%\dotfiles\logs\nvidia-cache-clean.log (not written for -WhatIf runs).
# NOTE: ASCII-only on purpose so it parses under Windows PowerShell 5.1 (used by scheduled tasks).
[CmdletBinding(SupportsShouldProcess = $true)]
param(
  [string]$Root = "$env:ProgramData\NVIDIA Corporation\NVIDIA App\UpdateFramework\ota-artifacts",
  [version]$InstalledVersion
)

$LogDir = Join-Path $env:LOCALAPPDATA 'dotfiles\logs'
$Log = Join-Path $LogDir 'nvidia-cache-clean.log'
function Write-Log([string]$Message) {
  Write-Host $Message
  if ($WhatIfPreference) { return }
  New-Item -ItemType Directory -Force -Path $LogDir | Out-Null
  Add-Content -LiteralPath $Log -Value ('{0:yyyy-MM-dd HH:mm:ss}  {1}' -f (Get-Date), $Message.Trim())
}

function Get-InstalledDriverVersion {
  $keys = 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*',
          'HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*'
  $entry = Get-ItemProperty $keys -EA SilentlyContinue |
    Where-Object { $_.DisplayName -like 'NVIDIA Graphics Driver *' } | Select-Object -First 1
  if ($entry -and $entry.DisplayVersion -match '^\d+\.\d+$') { return [version]$entry.DisplayVersion }
  return $null
}

function Get-PackageVersion([string]$PackageDir, [string]$UnpackedDir) {
  # The packed installer is named "<version>-notebook-...exe"; the unpacked copy has setup.cfg with version="...".
  if (Test-Path -LiteralPath $PackageDir) {
    $exe = Get-ChildItem -LiteralPath $PackageDir -Filter '*.exe' -File -EA SilentlyContinue |
      Where-Object { $_.Name -match '^(\d{3}\.\d{2})-' } | Select-Object -First 1
    if ($exe) { return $Matches[1] }
  }
  $cfg = Join-Path $UnpackedDir 'setup.cfg'
  if (Test-Path -LiteralPath $cfg) {
    $m = Select-String -LiteralPath $cfg -Pattern '<setup [^>]*version="(\d+\.\d+)"' | Select-Object -First 1
    if ($m) { return $m.Matches[0].Groups[1].Value }
  }
  return $null
}

function Get-DirBytes([string]$Path) {
  if (-not (Test-Path -LiteralPath $Path)) { return 0 }
  $sum = (Get-ChildItem -LiteralPath $Path -Recurse -File -Force -EA SilentlyContinue | Measure-Object Length -Sum).Sum
  if ($sum) { return [int64]$sum } else { return 0 }
}

if (-not (Test-Path -LiteralPath $Root)) { Write-Log 'No NVIDIA ota-artifacts folder - nothing to do.'; return }
if (-not $InstalledVersion) { $InstalledVersion = Get-InstalledDriverVersion }
if (-not $InstalledVersion) { Write-Log 'FAILED: installed NVIDIA driver version not found - nothing deleted.'; exit 1 }
Write-Host "Installed driver: $InstalledVersion"

$freed = [int64]0
foreach ($channel in 'grd', 'crd') {
  $channelDir = Join-Path $Root $channel
  $unpackedRoot = Join-Path $channelDir 'post-processing'
  $ids = @()
  $ids += Get-ChildItem -LiteralPath $channelDir -Directory -Force -EA SilentlyContinue |
    Where-Object { $_.Name -ne 'post-processing' } | ForEach-Object { $_.Name }
  $ids += Get-ChildItem -LiteralPath $unpackedRoot -Directory -Force -EA SilentlyContinue | ForEach-Object { $_.Name }
  foreach ($id in ($ids | Sort-Object -Unique)) {
    $packageDir = Join-Path $channelDir $id
    $unpackedDir = Join-Path $unpackedRoot $id
    $version = Get-PackageVersion $packageDir $unpackedDir
    $bytes = (Get-DirBytes $packageDir) + (Get-DirBytes $unpackedDir)
    $label = '{0}\{1} ({2}, {3:N2} GB)' -f $channel, $id, $(if ($version) { $version } else { 'version unknown' }), ($bytes / 1GB)
    if (-not $version) { Write-Log "  keep    $label"; continue }
    if ([version]$version -gt $InstalledVersion) { Write-Log "  keep    $label - newer than installed"; continue }
    if ($PSCmdlet.ShouldProcess($label, 'Delete')) {
      foreach ($dir in $packageDir, $unpackedDir) {
        if (Test-Path -LiteralPath $dir) { Remove-Item -LiteralPath $dir -Recurse -Force -EA SilentlyContinue }
      }
      if ((Test-Path -LiteralPath $packageDir) -or (Test-Path -LiteralPath $unpackedDir)) {
        Write-Log "  FAILED to fully delete $label"
      } else {
        Write-Log "  deleted $label"
        $freed += $bytes
      }
    }
  }
}
Write-Log ('installed driver {0}; freed {1:N2} GB' -f $InstalledVersion, ($freed / 1GB))
