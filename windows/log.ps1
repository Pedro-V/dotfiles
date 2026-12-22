# Write-Log and Limit-Text for the scheduled scripts (health-check.ps1, nvidia-cache-clean.ps1, wsl-compact.ps1).
# Dot-source it, then set $Log in the script to the log file's path.
# NOTE: ASCII-only on purpose so it parses under Windows PowerShell 5.1 (used by scheduled tasks).

function Write-Log([string]$Message) {
  # One entry per line, as health-check.ps1 only reads stamped lines: line breaks become spaces, and NULs
  # (from UTF-16 command output) and other control characters are dropped.
  $Message = ($Message -replace '[\r\n]+', ' ') -replace '[\x00-\x08\x0B\x0C\x0E-\x1F\x7F]', ''
  $line = '{0:yyyy-MM-dd HH:mm:ss}  {1}' -f (Get-Date), $Message.Trim()
  Write-Host $line
  # A -WhatIf run only previews: return here instead of letting New-Item and Add-Content print a
  # "What if" line for every entry.
  if ($WhatIfPreference) { return }
  New-Item -ItemType Directory -Force -Path (Split-Path -Parent $Log) | Out-Null
  Add-Content -LiteralPath $Log -Value $line
}

function Limit-Text([string]$Text, [int]$Max = 240) {
  if ($Text.Length -gt $Max) { $Text.Substring(0, $Max - 3) + '...' } else { $Text }
}
