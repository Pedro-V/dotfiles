# Weekly health check: alerts with a desktop message when the dotfiles links drift or a maintenance task fails.
# Checks: link_maker.py --dry-run, FAILED lines in the task logs, the NvidiaCacheClean and WslCompact task results,
# WSL's NAT network against apply.ps1's $WslNatNetwork, VirtualBox VMs powered off for $VmIdleDays days, clones out
# of step with origin/main, and, in the Arch distro, link drift, failed systemd units and weekly timers that do not
# run. The distro is never started: arch/status.sh writes its state to state\arch-status.txt at each boot.
# apply.ps1 registers this to run daily; a check runs when 7 days have passed since the last completed one.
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
$LogDir   = Join-Path $env:LOCALAPPDATA 'dotfiles\logs'
$StateDir = Join-Path $env:LOCALAPPDATA 'dotfiles\state'
$Log      = Join-Path $LogDir 'health-check.log'
$Stamp    = Join-Path $StateDir 'health-check.txt'
New-Item -ItemType Directory -Force -Path $LogDir, $StateDir | Out-Null
. (Join-Path $PSScriptRoot 'log.ps1')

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

function Select-LinkFindings([string[]]$Out, [int]$ExitCode, [string]$Prefix) {
  $found = @($Out -split "`r?`n" | ForEach-Object { $_.Trim() } | Where-Object { $_ -match '^\[(would|fail)\]' } |
    ForEach-Object { "${Prefix}: $_" })
  # A crash (missing clone, Python error) prints no [fail] line, so the exit code is the only sign of it.
  if ($ExitCode -ne 0 -and $found.Count -eq 0) {
    $found += "${Prefix}: link_maker.py exited ${ExitCode}: $(Limit-Text (($Out | Where-Object { $_ }) -join ' ').Trim())"
  }
  $found
}

function Get-LinkFindings {
  $python = Get-Command python -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
  if (-not $python) {
    $python = Get-Command py -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
  }
  if (-not $python) { return @('links: python not found, link_maker.py could not run') }
  # Redirected stderr becomes error records in Windows PowerShell 5.1, so 'Stop' must not apply here.
  $ErrorActionPreference = 'Continue'
  $out = @(& $python.Source (Join-Path $Repo 'link_maker.py') --dry-run --color never 2>&1 | ForEach-Object { "$_" })
  Select-LinkFindings $out $LASTEXITCODE 'links'
}

function Get-LogFindings([datetime]$Since) {
  $dir = Join-Path $env:LOCALAPPDATA 'dotfiles\logs'
  $found = @()
  foreach ($file in Get-ChildItem -LiteralPath $dir -Filter '*.log' -File | Where-Object { $_.Name -ne 'health-check.log' }) {
    foreach ($line in Get-Content -LiteralPath $file.FullName) {
      if ($line -notmatch '^(\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2})\s+(.*FAILED.*)$') { continue }
      $when = [datetime]::ParseExact($Matches[1], 'yyyy-MM-dd HH:mm:ss', [Globalization.CultureInfo]::InvariantCulture)
      if ($when -gt $Since) { $found += "log $($file.Name): $($Matches[1]) $($Matches[2].Trim())" }
    }
  }
  $found
}

function Get-TaskFindings {
  $found = @()
  foreach ($name in 'NvidiaCacheClean', 'WslCompact') {
    $task = Get-ScheduledTask -TaskName $name -ErrorAction SilentlyContinue
    if (-not $task) { $found += "task ${name}: not registered"; continue }
    $code = (Get-ScheduledTaskInfo -TaskName $name).LastTaskResult
    # 267011 (0x41303): has not yet run. 267009 (0x41301): running now.
    if ($code -ne 0 -and $code -ne 267011 -and $code -ne 267009) {
      $found += ('task {0}: last result 0x{1:X} ({1})' -f $name, [uint32]$code)
    }
  }
  $found
}

# The pinned range is read from apply.ps1's $WslNatNetwork, so it is configured in one place.
function Get-PinnedWslNatNetwork([string]$ApplyScript = (Join-Path $PSScriptRoot 'apply.ps1')) {
  $ast = [System.Management.Automation.Language.Parser]::ParseFile($ApplyScript, [ref]$null, [ref]$null)
  $assign = $ast.FindAll({ param($n)
      $n -is [System.Management.Automation.Language.AssignmentStatementAst] -and
      $n.Left -is [System.Management.Automation.Language.VariableExpressionAst] -and
      $n.Left.VariablePath.UserPath -eq 'WslNatNetwork' }, $false) | Select-Object -First 1
  if ($assign -and $assign.Right.Expression -is [System.Management.Automation.Language.StringConstantExpressionAst]) {
    $assign.Right.Expression.Value
  }
}

# A WSL update or reset can bring back a NAT range inside Docker's 172.17.0.0/16; WSL then only warns at start.
function Get-WslNatFindings([string]$Expected, [string]$Key = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Lxss') {
  if (-not $Expected) { return @('wsl nat: $WslNatNetwork not found in apply.ps1') }
  if (-not (Test-Path -LiteralPath $Key)) { return @() }  # WSL is not installed
  $actual = (Get-ItemProperty -LiteralPath $Key -ErrorAction SilentlyContinue).NatNetwork
  if ($actual -eq $Expected) { return @() }
  if (-not $actual) { $actual = 'not set' }
  @("wsl nat: NatNetwork is $actual, expected $Expected; run 'wsl --shutdown', then '.\apply.ps1 -Modules wsl' elevated")
}

# VirtualBox VMs left powered off for weeks hold many GB on C:. Only reported, never deleted.
# $VBoxManage may be a path or, in tests, a scriptblock that stands in for it.
function Get-StaleVmFindings([int]$Days, $VBoxManage = (Join-Path $env:ProgramFiles 'Oracle\VirtualBox\VBoxManage.exe'),
                             [datetime]$Now = (Get-Date)) {
  if ($VBoxManage -isnot [scriptblock] -and -not (Test-Path -LiteralPath $VBoxManage)) { return @() }  # not installed
  $ErrorActionPreference = 'Continue'
  $list = @(& $VBoxManage list vms 2>&1 | ForEach-Object { "$_" })
  if ($LASTEXITCODE -ne 0) { return @("vm: VBoxManage list vms exited ${LASTEXITCODE}: $(Limit-Text ($list -join ' '))") }
  $found = @()
  foreach ($entry in $list) {
    if ($entry -notmatch '^"(.+)" \{([0-9a-fA-F-]+)\}$') { continue }
    $name = $Matches[1]; $uuid = $Matches[2]
    $info = @(& $VBoxManage showvminfo $uuid --machinereadable 2>&1 | ForEach-Object { "$_" })
    if ($LASTEXITCODE -ne 0) { $found += "vm ${name}: VBoxManage showvminfo exited $LASTEXITCODE"; continue }
    $props = @{}
    foreach ($line in $info) { if ($line -match '^"?([^"=]+)"?="(.*)"$') { $props[$Matches[1]] = $Matches[2] } }
    if ($props['VMState'] -notin 'poweroff', 'aborted', 'saved') { continue }
    # VMStateChangeTime is UTC, with nanoseconds that [datetime] cannot parse.
    if ($props['VMStateChangeTime'] -notmatch '^(\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2})') { continue }
    $since = [datetime]::SpecifyKind([datetime]::ParseExact($Matches[1], 'yyyy-MM-ddTHH:mm:ss',
      [Globalization.CultureInfo]::InvariantCulture), [DateTimeKind]::Utc).ToLocalTime()
    if ($Now - $since -lt [TimeSpan]::FromDays($Days)) { continue }
    $size = 0
    if ($props['CfgFile']) {
      $size = (Get-ChildItem -LiteralPath (Split-Path -Parent $props['CfgFile']) -Recurse -File -Force -ErrorAction SilentlyContinue |
        Measure-Object Length -Sum).Sum
    }
    $found += ("vm {0}: {1} since {2:yyyy-MM-dd}, {3:N1} GB; if unused, run 'VBoxManage unregistervm `"{0}`" --delete'" -f
      $name, $props['VMState'], $since, ($size / 1GB))
  }
  $found
}

# Compares HEAD of the Windows clone with origin/main after a fetch, and looks for uncommitted changes.
function Get-CloneFindings([string]$Path) {
  $ErrorActionPreference = 'Continue'
  $env:GIT_TERMINAL_PROMPT = '0'
  $found = @()
  $ssh = "$(& git -C $Path config core.sshCommand)"
  if (-not $ssh) { $ssh = 'ssh' }
  # BatchMode: a key that asks for a passphrase fails instead of waiting for input nobody sees.
  $out = @(& git -C $Path -c "core.sshCommand=$ssh -o BatchMode=yes" fetch --quiet origin 2>&1 | ForEach-Object { "$_" })
  if ($LASTEXITCODE -ne 0) { $found += "clone windows: git fetch exited ${LASTEXITCODE}: $(Limit-Text ($out -join ' ').Trim())" }
  $found += Compare-CloneHead $Path 'HEAD' 'windows'
  $changed = @(& git -C $Path status --porcelain 2>$null | Where-Object { $_ }).Count
  if ($changed) { $found += "clone windows: $changed uncommitted change(s)" }
  $found
}

# $Commit may come from another clone, so it can be missing from the repository at $Path: it was never pushed.
function Compare-CloneHead([string]$Path, [string]$Commit, [string]$Name) {
  $ErrorActionPreference = 'Continue'
  & git -C $Path cat-file -e "$Commit^{commit}" 2>$null
  if ($LASTEXITCODE -ne 0) { return @("clone ${Name}: HEAD $Commit is not on origin/main; push it") }
  $counts = "$(& git -C $Path rev-list --left-right --count "$Commit...origin/main" 2>$null)"
  if ($counts -notmatch '^(\d+)\s+(\d+)$') { return @("clone ${Name}: could not compare HEAD with origin/main") }
  $ahead = [int]$Matches[1]; $behind = [int]$Matches[2]
  if ($ahead) { "clone ${Name}: $ahead commit(s) ahead of origin/main" }
  if ($behind) { "clone ${Name}: $behind commit(s) behind origin/main" }
}

# Reads the file that arch/status.sh writes at every boot of the distro and when HEAD of its clone moves.
function Get-ArchStatusFindings([string]$File, [string]$Path, [int]$TimerDays = 8, [int]$StatusDays = 14,
                                [datetime]$Now = (Get-Date)) {
  if (-not (Test-Path -LiteralPath $File)) {
    return @("arch: no status file; run 'sudo sh arch/apply.sh' in the distro")
  }
  $status = @{ timer = @(); failed = @(); link = @() }
  foreach ($line in Get-Content -LiteralPath $File -Encoding UTF8) {
    $key, $value = $line -split '=', 2
    if ($key -in 'timer', 'failed', 'link') { $status[$key] += $value } else { $status[$key] = $value }
  }
  if ("$($status.generated)" -notmatch '^\d+$' -or "$($status.link_exit)" -notmatch '^\d+$') {
    return @("arch: status file $File is incomplete")
  }
  $written = [DateTimeOffset]::FromUnixTimeSeconds([long]$status.generated)
  $found = @()
  if (([DateTimeOffset]$Now) - $written -gt [TimeSpan]::FromDays($StatusDays)) {
    $found += 'arch: status last written {0:yyyy-MM-dd}, over {1} days ago' -f $written.LocalDateTime, $StatusDays
  }
  # Measured from the time of the status: a timer cannot run while the distro is stopped.
  foreach ($entry in $status.timer) {
    $unit, $last = $entry -split ' ', 2
    if ([long]$last -eq 0) { $found += "arch: $unit has never run"; continue }
    $ran = [DateTimeOffset]::FromUnixTimeSeconds([long]$last)
    if ($written - $ran -gt [TimeSpan]::FromDays($TimerDays)) {
      $found += 'arch: {0} last ran {1:yyyy-MM-dd}, over {2} days before the status' -f $unit, $ran.LocalDateTime, $TimerDays
    }
  }
  $found += @($status.failed | ForEach-Object { "arch: failed unit $_" })
  $found += Select-LinkFindings $status.link ([int]$status.link_exit) 'arch links'
  $found += Compare-CloneHead $Path $status.head 'arch'
  if ([int]$status.dirty) { $found += "clone arch: $($status.dirty) uncommitted change(s)" }
  $found
}

function Get-ArchFindings {
  if ((Get-Distros) -notcontains $Distro) { return @() }
  $file = Join-Path $StateDir 'arch-status.txt'
  if ((Get-Distros -Running) -contains $Distro) {
    # The boot-time status of a distro that is up can be days old, so write a new one.
    $ErrorActionPreference = 'Continue'
    $target = "$(& wsl.exe -d $Distro -- wslpath -u ($file -replace '\\', '/') 2>$null)".Trim()
    $out = @(& wsl.exe -d $Distro --cd '~' -- sh "$DistroRepo/arch/status.sh" $target 2>&1 | ForEach-Object { "$_" -replace "`0", '' })
    if ($LASTEXITCODE -ne 0) { "arch: status.sh exited ${LASTEXITCODE}: $(Limit-Text ($out -join ' ').Trim())" }
  }
  Get-ArchStatusFindings $file $Repo
}

function Limit-Text([string]$Text, [int]$Max = 240) {
  if ($Text.Length -gt $Max) { $Text.Substring(0, $Max - 3) + '...' } else { $Text }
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

  $findings = @()
  $findings += Get-LinkFindings
  $findings += Get-LogFindings $since
  $findings += Get-TaskFindings
  $findings += Get-WslNatFindings (Get-PinnedWslNatNetwork)
  $findings += Get-StaleVmFindings $VmIdleDays
  $findings += Get-CloneFindings $Repo  # fetches origin/main, which the Arch clone is compared with
  $findings += Get-ArchFindings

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
