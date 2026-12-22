# The dotfiles or ai-config clone is ahead of or behind origin/main, or has uncommitted changes.
# NOTE: ASCII-only on purpose so it parses under Windows PowerShell 5.1 (used by scheduled tasks).

# Compares HEAD of the clone at $Path with origin/main after a fetch, and looks for uncommitted changes.
function Get-CloneFindings([string]$Path, [string]$Name) {
  if (-not (Test-Path -LiteralPath $Path)) { return @("clone ${Name}: not found at $Path") }
  $ErrorActionPreference = 'Continue'
  $env:GIT_TERMINAL_PROMPT = '0'
  $found = @()
  $ssh = "$(& git -C $Path config core.sshCommand)"
  if (-not $ssh) { $ssh = 'ssh' }
  # BatchMode: a key that asks for a passphrase fails instead of waiting for input nobody sees.
  $out = @(& git -C $Path -c "core.sshCommand=$ssh -o BatchMode=yes" fetch --quiet origin 2>&1 | ForEach-Object { "$_" })
  if ($LASTEXITCODE -ne 0) { $found += "clone ${Name}: git fetch exited ${LASTEXITCODE}: $(Limit-Text ($out -join ' ').Trim())" }
  $found += Compare-CloneHead $Path 'HEAD' $Name
  $changed = @(& git -C $Path status --porcelain 2>$null | Where-Object { $_ }).Count
  if ($changed) { $found += "clone ${Name}: $changed uncommitted change(s)" }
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
