#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.5.0' }

# Tests for windows/apply.ps1. The functions are loaded without running the script body, which needs elevation and
# changes the system. 'apply.ps1 as a script' runs a copy without the elevation requirement, only for the firefox
# module and with a temporary APPDATA.

BeforeAll {
    $scriptPath = Join-Path $PSScriptRoot '..\windows\apply.ps1'
    $tokens = $null; $errors = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseFile(
        (Resolve-Path $scriptPath).Path, [ref]$tokens, [ref]$errors)
    foreach ($name in 'Step', 'Add-Failure', 'Invoke-Module', 'Invoke-Native', 'Complete-Apply', 'Select-StaleWslNetwork',
                     'Invoke-Debloat') {
        $def = $ast.EndBlock.Statements |
            Where-Object { $_ -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $_.Name -eq $name } |
            Select-Object -First 1
        if (-not $def) { throw "Function '$name' not found at top level of $scriptPath" }
        . ([scriptblock]::Create($def.Extent.Text))
    }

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

Describe 'Error reporting' {
    BeforeEach {
        $ErrorActionPreference = 'Stop'  # as in apply.ps1
        $Failures = New-Object System.Collections.Generic.List[string]
        Mock Write-Host { }
    }

    It 'returns 0 when every module succeeds' {
        Invoke-Module 'good' { }
        Complete-Apply | Should -Be 0
    }

    It 'records a module that throws, goes on with the next and returns 1' {
        $ran = @{}
        Invoke-Module 'bad' { throw 'broken'; $ran.bad = 1 }
        Invoke-Module 'good' { $ran.good = 1 }
        $Failures | Should -Be @('bad: broken')
        $ran.Keys | Should -Be @('good')
        Complete-Apply | Should -Be 1
    }

    It 'records a cmdlet error' {
        Invoke-Module 'bad' { Get-Item -LiteralPath (Join-Path $TestDrive 'missing') }
        $Failures | Should -BeLike 'bad: *missing*'
    }

    It 'records a native command that fails, with its output' {
        Invoke-Module 'bad' { Invoke-Native { cmd.exe /c 'echo no access 1>&2 & exit 5' } }
        $Failures | Should -BeLike 'bad: cmd.exe * exited 5: no access'
    }

    It 'records a native command that is not found' {
        Invoke-Module 'bad' { Invoke-Native { no-such-program.exe } }
        $Failures | Should -BeLike 'bad: *no-such-program.exe*'
    }

    It 'ignores what a successful native command writes to stderr' {
        Invoke-Module 'good' { Invoke-Native { cmd.exe /c 'echo done 1>&2' } | Out-Null }
        $Failures | Should -HaveCount 0
    }

    It 'records each package that cannot be removed and still tries the others' {
        function Get-AppxPackage { param([switch]$AllUsers, $Name) }
        function Remove-AppxPackage { param($Package, [switch]$AllUsers) }
        function Get-AppxProvisionedPackage { param([switch]$Online) }
        function Remove-AppxProvisionedPackage { param([switch]$Online, $PackageName, [switch]$AllUsers) }
        $DebloatAppx = 'One', 'Two'
        Mock Get-AppxPackage { $n = $Name.Trim('*'); [pscustomobject]@{ Name = $n; PackageFullName = "$n-full" } }
        Mock Remove-AppxPackage { if ($Package -eq 'One-full') { throw 'in use' } }
        Mock Get-AppxProvisionedPackage { [pscustomobject]@{ DisplayName = 'Two'; PackageName = 'Two-prov' } }
        Mock Remove-AppxProvisionedPackage { throw 'denied' }
        Invoke-Module 'debloat' { Invoke-Debloat }
        $Failures | Should -Be @('debloat: could not remove One: in use', 'debloat: could not deprovision Two: denied')
        Should -Invoke Remove-AppxPackage -Times 1 -Exactly -ParameterFilter { $Package -eq 'Two-full' }
    }
}

Describe 'apply.ps1 as a script' {
    BeforeAll {
        $script:copy = Join-Path $TestDrive 'windows'
        Copy-Item (Join-Path $PSScriptRoot '..\windows') $script:copy -Recurse
        $file = Join-Path $script:copy 'apply.ps1'
        (Get-Content $file) -replace '^#Requires -RunAsAdministrator', '' | Set-Content $file
        function Invoke-Apply([string]$ProfilePath) {
            $appdata = Join-Path $TestDrive ([guid]::NewGuid())
            $firefox = New-Item -ItemType Directory (Join-Path $appdata 'Mozilla\Firefox\good')
            Set-Content (Join-Path $firefox.Parent.FullName 'profiles.ini') '[Install1]', "Default=$ProfilePath"
            $saved = $env:APPDATA
            try {
                $env:APPDATA = $appdata
                $out = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $file -Modules firefox 2>&1 | Out-String
                @{ Code = $LASTEXITCODE; Out = $out; Installed = Test-Path (Join-Path $firefox.FullName 'user.js') }
            } finally { $env:APPDATA = $saved }
        }
    }

    It 'exits 0 when the module succeeds' {
        $run = Invoke-Apply 'good'
        $run.Out | Should -BeLike '*Baseline applied*'
        $run.Code | Should -Be 0
        $run.Installed | Should -BeTrue
    }

    It 'exits 1 and lists the error when the module fails' {
        $run = Invoke-Apply 'missing'
        $run.Out | Should -BeLike '*1 error(s)*firefox: *'
        $run.Out | Should -Not -BeLike '*Baseline applied*'
        $run.Code | Should -Be 1
    }
}
