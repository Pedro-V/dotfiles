# Compacts a WSL distro's disk file (ext4.vhdx) at most once every 30 days.
# The disk file never shrinks when files are deleted inside Linux; `wsl --manage <distro> --compact`
# returns the space that Linux has trimmed (see arch/README.md for the weekly fstrim).
# apply.ps1 registers this to run daily; a day when any distro is running is skipped and retried.
# Log: %LOCALAPPDATA%\dotfiles\logs\wsl-compact.log (one line per compact, skip or failure).
# -Force compacts regardless of the 30-day interval.
# NOTE: ASCII-only on purpose so it parses under Windows PowerShell 5.1 (used by scheduled tasks).
param(
  [string]$Distro = 'archlinux',
  [int]$IntervalDays = 30,
  [switch]$Force
)
$ErrorActionPreference = 'Stop'

$LogDir   = Join-Path $env:LOCALAPPDATA 'dotfiles\logs'
$StateDir = Join-Path $env:LOCALAPPDATA 'dotfiles\state'
$Log      = Join-Path $LogDir 'wsl-compact.log'
$Stamp    = Join-Path $StateDir "wsl-compact-$Distro.txt"
New-Item -ItemType Directory -Force -Path $LogDir, $StateDir | Out-Null

function Write-Log([string]$Message) {
  # One entry per line, as health-check.ps1 only reads stamped lines: line breaks become spaces, and NULs
  # (from UTF-16 command output) and other control characters are dropped.
  $Message = ($Message -replace '[\r\n]+', ' ') -replace '[\x00-\x08\x0B\x0C\x0E-\x1F\x7F]', ''
  $line = '{0:yyyy-MM-dd HH:mm:ss}  {1}' -f (Get-Date), $Message.Trim()
  Write-Host $line
  Add-Content -LiteralPath $Log -Value $line
}
function Invoke-Wsl([string[]]$Arguments) {
  # wsl.exe prints warnings (such as a NAT network overlap) on stderr. Windows PowerShell 5.1 turns
  # redirected stderr into errors, which 'Stop' would make fatal, so only the exit code decides failure.
  $ErrorActionPreference = 'Continue'
  $env:WSL_UTF8 = '1'
  $out = (& wsl.exe @Arguments 2>&1 | ForEach-Object { "$_" } | Out-String) -replace "`0", ''
  New-Object psobject -Property @{ ExitCode = $LASTEXITCODE; Output = $out.Trim() }
}
function Get-RunningDistros {
  # stdout only: a warning on stderr must not count as a running distro.
  $ErrorActionPreference = 'Continue'
  $env:WSL_UTF8 = '1'
  @(& wsl.exe --list --running --quiet 2>$null | ForEach-Object { ("$_" -replace "`0", '').Trim() } | Where-Object { $_ })
}
function Get-DistroVhdx([string]$Name) {
  $entry = Get-ChildItem 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Lxss' -EA SilentlyContinue |
    Get-ItemProperty | Where-Object { $_.DistributionName -eq $Name } | Select-Object -First 1
  if (-not $entry) { return $null }
  $file = if ($entry.VhdFileName) { $entry.VhdFileName } else { 'ext4.vhdx' }
  Join-Path $entry.BasePath $file
}

if (-not $Force -and (Test-Path -LiteralPath $Stamp)) {
  $last = [datetime]::Parse((Get-Content -LiteralPath $Stamp -Raw).Trim(), [Globalization.CultureInfo]::InvariantCulture)
  if ((Get-Date) - $last -lt [TimeSpan]::FromDays($IntervalDays)) { exit 0 }
}

$vhdx = Get-DistroVhdx $Distro
if (-not $vhdx -or -not (Test-Path -LiteralPath $vhdx)) { Write-Log "FAILED: disk file for distro '$Distro' not found"; exit 1 }

$running = Get-RunningDistros
if ($running.Count -gt 0) { Write-Log "skipped: WSL distros running ($($running -join ', '))"; exit 0 }

try {
  # No distro is running, so this only stops the idle utility VM that keeps the disk file open.
  Invoke-Wsl @('--shutdown') | Out-Null
  $before = (Get-Item -LiteralPath $vhdx).Length
  $result = Invoke-Wsl @('--manage', $Distro, '--compact')
  $after  = (Get-Item -LiteralPath $vhdx).Length
  if ($result.ExitCode -ne 0) { throw "wsl --compact exited $($result.ExitCode): $($result.Output)" }
  Set-Content -LiteralPath $Stamp -Value (Get-Date).ToString('o', [Globalization.CultureInfo]::InvariantCulture)
  Write-Log ('compacted {0}: {1:N2} GB -> {2:N2} GB' -f $Distro, ($before / 1GB), ($after / 1GB))
} catch {
  Write-Log "FAILED: $($_.Exception.Message)"
  exit 1
}
