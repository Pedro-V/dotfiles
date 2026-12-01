#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.5.0' }

# Tests for Select-StaleWslNetwork in windows/apply.ps1. Only that function definition is loaded; the script body
# (which needs elevation and changes the system) is not run.

BeforeAll {
    $scriptPath = Join-Path $PSScriptRoot '..\windows\apply.ps1'
    $tokens = $null; $errors = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseFile(
        (Resolve-Path $scriptPath).Path, [ref]$tokens, [ref]$errors)
    $def = $ast.EndBlock.Statements |
        Where-Object { $_ -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $_.Name -eq 'Select-StaleWslNetwork' } |
        Select-Object -First 1
    if (-not $def) { throw "Function 'Select-StaleWslNetwork' not found at top level of $scriptPath" }
    . ([scriptblock]::Create($def.Extent.Text))

    # `hnsdiag list networks` output, with the trailing spaces hnsdiag prints after some values.
    function New-HnsNetwork([string]$Id, [string]$Name, [string]$Subnet) {
        "Network : $Id"
        "    Name             : $Name"
        '    Type             : ICS             '
        "    Subnet Address   : $Subnet "
        "    Gateway          : $($Subnet -replace '\.\d+/\d+$', '.1')"
    }
    $script:pinned = '172.29.144.0/20'
}

Describe 'Select-StaleWslNetwork' {
    It 'returns the WSL network on another range, with its id, name and subnet' {
        $out = New-HnsNetwork '11111111-1111-1111-1111-111111111111' 'WSL (Hyper-V firewall)' '172.17.144.0/20'
        $stale = @(Select-StaleWslNetwork $out $script:pinned)
        $stale | Should -HaveCount 1
        $stale[0].Id | Should -Be '11111111-1111-1111-1111-111111111111'
        $stale[0].Name | Should -Be 'WSL (Hyper-V firewall)'
        $stale[0].Subnet | Should -Be '172.17.144.0/20'
    }

    It 'returns nothing for the WSL network on the pinned range' {
        $out = New-HnsNetwork '790E58B4-7939-4434-9358-89AE7DDBE87E' 'WSL (Hyper-V firewall)' $script:pinned
        @(Select-StaleWslNetwork $out $script:pinned) | Should -HaveCount 0
    }

    It 'returns nothing when no network is saved' {
        @(Select-StaleWslNetwork @() $script:pinned) | Should -HaveCount 0
    }

    It 'ignores networks that are not WSL''s, whatever their range' {
        $out = @(
            New-HnsNetwork 'aaaaaaaa-0000-0000-0000-000000000001' 'Default Switch' '172.17.0.0/20'
            New-HnsNetwork 'aaaaaaaa-0000-0000-0000-000000000002' 'nat' '172.18.0.0/16'
        )
        @(Select-StaleWslNetwork $out $script:pinned) | Should -HaveCount 0
    }

    It 'picks only the stale WSL network out of several' {
        $out = @(
            New-HnsNetwork 'aaaaaaaa-0000-0000-0000-000000000001' 'Default Switch' '172.17.0.0/20'
            New-HnsNetwork 'aaaaaaaa-0000-0000-0000-000000000002' 'WSL (Hyper-V firewall)' '172.17.144.0/20'
            New-HnsNetwork 'aaaaaaaa-0000-0000-0000-000000000003' 'WSL' $script:pinned
        )
        @(Select-StaleWslNetwork $out $script:pinned | ForEach-Object { $_.Id }) |
            Should -Be @('aaaaaaaa-0000-0000-0000-000000000002')
    }
}
