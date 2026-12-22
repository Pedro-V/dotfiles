# A task log has a FAILED line since the last check.
# NOTE: ASCII-only on purpose so it parses under Windows PowerShell 5.1 (used by scheduled tasks).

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
