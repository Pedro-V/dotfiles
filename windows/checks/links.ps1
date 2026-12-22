# Dotfiles links drift from what link_maker.py would create.
# NOTE: ASCII-only on purpose so it parses under Windows PowerShell 5.1 (used by scheduled tasks).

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
