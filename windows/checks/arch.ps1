# In the Arch distro: link drift, clone drift, failed units, or a maintenance job without a recent success.
# NOTE: ASCII-only on purpose so it parses under Windows PowerShell 5.1 (used by scheduled tasks).

# Reads the file that arch/status.sh writes at every boot of the distro and when HEAD of its clone moves.
function Get-ArchStatusFindings([string]$File, [string]$Path, [int]$JobDays = 15, [int]$StatusDays = 14,
                                [datetime]$Now = (Get-Date)) {
  if (-not (Test-Path -LiteralPath $File)) {
    return @("arch: no status file; run 'sudo sh arch/apply.sh' in the distro")
  }
  $status = @{ job = @(); failed = @(); link = @() }
  foreach ($line in Get-Content -LiteralPath $File -Encoding UTF8) {
    $key, $value = $line -split '=', 2
    if ($key -in 'job', 'failed', 'link') { $status[$key] += $value } else { $status[$key] = $value }
  }
  if ("$($status.generated)" -notmatch '^\d+$' -or "$($status.link_exit)" -notmatch '^\d+$') {
    return @("arch: status file $File is incomplete")
  }
  $written = [DateTimeOffset]::FromUnixTimeSeconds([long]$status.generated)
  $found = @()
  if (([DateTimeOffset]$Now) - $written -gt [TimeSpan]::FromDays($StatusDays)) {
    $found += 'arch: status last written {0:yyyy-MM-dd}, over {1} days ago' -f $written.LocalDateTime, $StatusDays
  }
  # Measured from the time of the status: a job cannot run while the distro is stopped.
  foreach ($entry in $status.job) {
    $unit, $succeeded, $since = $entry -split ' '
    if ([long]$since -eq 0) { $found += "arch: successes of $unit are not recorded; run 'sudo sh arch/apply.sh' in the distro"; continue }
    # A job without a success yet gets the same time, from when recording started.
    $from = [DateTimeOffset]::FromUnixTimeSeconds([Math]::Max([long]$succeeded, [long]$since))
    if ($written - $from -gt [TimeSpan]::FromDays($JobDays)) {
      $found += $(if ([long]$succeeded) {
        'arch: {0} last succeeded {1:yyyy-MM-dd}, over {2} days before the status' -f $unit,
          [DateTimeOffset]::FromUnixTimeSeconds([long]$succeeded).LocalDateTime, $JobDays
      } else {
        'arch: {0} has not succeeded since {1:yyyy-MM-dd}, when recording started' -f $unit, $from.LocalDateTime
      })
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
