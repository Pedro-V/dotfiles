# A VirtualBox VM has been powered off for 60 days or more (reported, never deleted).
# NOTE: ASCII-only on purpose so it parses under Windows PowerShell 5.1 (used by scheduled tasks).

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
