# Weekly health check: alerts with a desktop message when a check in checks\ finds something. Each check is one file
# there, whose first line says what it reports; a check that throws becomes a finding, and the others still run.
# apply.ps1 registers this to run daily; the checks run when 7 days have passed since the last completed run.
# Log: %LOCALAPPDATA%\dotfiles\logs\health-check.log (one line per finding, or one ok line).
# -Force ignores the interval. -NoNotify prints and logs the findings without showing a message box.
# NOTE: ASCII-only on purpose so it parses under Windows PowerShell 5.1 (used by scheduled tasks).
param(
  [int]$IntervalDays = 7,
  [string]$Distro = 'archlinux',
  [string]$DistroRepo = 'repos/dotfiles',  # the clone inside the distro, relative to its home folder
  [int]$VmIdleDays = 60,                   # report a VirtualBox VM left powered off for this long
  [switch]$Force,
  [switch]$NoNotify
)
$ErrorActionPreference = 'Stop'

$Repo     = Split-Path -Parent $PSScriptRoot
$Clones   = [ordered]@{ 'dotfiles' = $Repo; 'ai-config' = Join-Path (Split-Path -Parent $Repo) 'ai-config' }
$LogDir   = Join-Path $env:LOCALAPPDATA 'dotfiles\logs'
$StateDir = Join-Path $env:LOCALAPPDATA 'dotfiles\state'
$Log      = Join-Path $LogDir 'health-check.log'
$Stamp    = Join-Path $StateDir 'health-check.txt'
New-Item -ItemType Directory -Force -Path $LogDir, $StateDir | Out-Null
. (Join-Path $PSScriptRoot 'log.ps1')
foreach ($file in Get-ChildItem -LiteralPath (Join-Path $PSScriptRoot 'checks') -Filter '*.ps1' -File) { . $file.FullName }

# In this order: the clones check fetches origin/main, which the Arch clone is then compared with.
$Checks = [ordered]@{
  'links'      = { Get-LinkFindings }
  'logs'       = { Get-LogFindings $since }
  'tasks'      = { Get-TaskFindings }
  'wsl-nat'    = { Get-WslNatFindings (Get-PinnedWslNatNetwork) }
  'vms'        = { Get-StaleVmFindings $VmIdleDays }
  'encryption' = { Get-EncryptionFindings }
  'clones'     = { foreach ($name in $Clones.Keys) { Get-CloneFindings $Clones[$name] $name } }
  'arch'       = { Get-ArchFindings }
}

# Returns a check's findings. An exception ends only that check, and is a finding after those it already returned.
function Invoke-Check([string]$Name, [scriptblock]$Body) {
  try { & $Body } catch { "check ${Name}: stopped by an error: $(Limit-Text $_.Exception.Message)" }
}

function Get-Distros([switch]$Running) {
  # stdout only: a warning on stderr must not count as a distro.
  $ErrorActionPreference = 'Continue'
  if (-not (Get-Command wsl.exe -ErrorAction SilentlyContinue)) { return @() }
  $env:WSL_UTF8 = '1'
  $wslArgs = @('--list', '--quiet') + $(if ($Running) { '--running' })
  @(& wsl.exe @wslArgs 2>$null | ForEach-Object { ("$_" -replace "`0", '').Trim() } | Where-Object { $_ })
}
function Test-ConsoleSession {
  # `query session` marks the current session with '>'. A box sent to a disconnected session is lost.
  $lines = @(& query.exe session 2>$null | ForEach-Object { "$_" })
  [bool]($lines | Where-Object { $_ -match '^\s*>' -and $_ -match 'console' })
}

function ConvertTo-Ascii([string]$Text) { $Text -replace '[^\x20-\x7E\r\n]', '?' }

function Send-Message([string[]]$Findings) {
  $shown = @($Findings | Select-Object -First 8 | ForEach-Object { Limit-Text $_ })
  $text = @("dotfiles health check: $($Findings.Count) finding(s)") + $shown
  if ($Findings.Count -gt $shown.Count) { $text += "... and $($Findings.Count - $shown.Count) more" }
  $text += "Full list: $Log"
  $file = Join-Path $env:TEMP 'dotfiles-health-check-msg.txt'
  Set-Content -LiteralPath $file -Value (ConvertTo-Ascii ($text -join "`r`n")) -Encoding ASCII
  try {
    $ErrorActionPreference = 'Continue'
    cmd.exe /c "msg.exe $env:USERNAME /TIME:43200 < `"$file`"" 2>&1 | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "msg.exe exited $LASTEXITCODE" }
  } finally { Remove-Item -LiteralPath $file -Force -ErrorAction SilentlyContinue }
}

try {
  $last = $null
  if (Test-Path -LiteralPath $Stamp) {
    $last = [datetime]::Parse((Get-Content -LiteralPath $Stamp -Raw).Trim(), [Globalization.CultureInfo]::InvariantCulture)
  }
  if (-not $Force -and $last -and ((Get-Date) - $last -lt [TimeSpan]::FromDays($IntervalDays))) { exit 0 }
  $since = if ($last) { $last } else { (Get-Date).AddDays(-$IntervalDays) }

  $findings = @(foreach ($name in $Checks.Keys) { Invoke-Check $name $Checks[$name] })

  if ($findings.Count -eq 0) {
    Write-Log 'ok: no findings'
  } else {
    foreach ($f in $findings) { Write-Log "finding: $f" }
    if (-not $NoNotify) {
      if (-not (Test-ConsoleSession)) { Write-Log 'deferred: session not on console'; exit 0 }
      Send-Message $findings
    }
  }
  Set-Content -LiteralPath $Stamp -Value (Get-Date).ToString('o', [Globalization.CultureInfo]::InvariantCulture)
} catch {
  Write-Log "FAILED: $($_.Exception.Message)"
  exit 1
}
