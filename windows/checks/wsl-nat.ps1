# WSL's NAT network differs from the range that apply.ps1 pins.
# NOTE: ASCII-only on purpose so it parses under Windows PowerShell 5.1 (used by scheduled tasks).

# The pinned range is read from apply.ps1's $WslNatNetwork, so it is configured in one place.
function Get-PinnedWslNatNetwork([string]$ApplyScript = (Join-Path $PSScriptRoot '..\apply.ps1')) {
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
