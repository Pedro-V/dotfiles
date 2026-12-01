#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.5.0' }

# Tests for windows/wsl-compact.ps1. Write-Log and Invoke-Wsl are loaded on their own; the end-to-end cases run
# the script with LOCALAPPDATA pointed at a test folder, so they never touch the real logs or state.

BeforeAll {
    $script:scriptPath = (Resolve-Path (Join-Path $PSScriptRoot '..\windows\wsl-compact.ps1')).Path
    $tokens = $null; $errors = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseFile($script:scriptPath, [ref]$tokens, [ref]$errors)
    $topLevel = $ast.EndBlock.Statements |
        Where-Object { $_ -is [System.Management.Automation.Language.FunctionDefinitionAst] }

    foreach ($name in 'Write-Log', 'Invoke-Wsl') {
        $def = $topLevel | Where-Object Name -eq $name | Select-Object -First 1
        if (-not $def) { throw "Function '$name' not found at top level of $script:scriptPath" }
        . ([scriptblock]::Create($def.Extent.Text))
    }
}

Describe 'Write-Log' {
    BeforeEach { $Log = Join-Path $TestDrive "$([guid]::NewGuid()).log" }

    It 'writes one stamped line' {
        Write-Log 'compacted archlinux: 12.00 GB -> 8.00 GB' 6>$null
        $lines = @(Get-Content -LiteralPath $Log)
        $lines | Should -HaveCount 1
        $lines[0] | Should -Match '^\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}  compacted archlinux: 12.00 GB -> 8.00 GB$'
    }

    It 'drops the NULs of UTF-16 output' {
        Write-Log "FAILED: w`0s`0l`0:`0 `0N`0A`0T" 6>$null
        Get-Content -LiteralPath $Log | Should -Match '  FAILED: wsl: NAT$'
    }

    It 'keeps a multi-line message on one line' {
        Write-Log "FAILED: wsl --compact exited 1: first`r`nsecond`nthird`r`n" 6>$null
        $lines = @(Get-Content -LiteralPath $Log)
        $lines | Should -HaveCount 1
        $lines[0] | Should -Match '  FAILED: wsl --compact exited 1: first second third$'
    }

    It 'drops other control characters but keeps tabs and non-ASCII text' {
        Write-Log "a`e[31mb`tc`u{7F}d cafe`u{301}" 6>$null
        Get-Content -LiteralPath $Log -Encoding utf8 | Should -Match "  a\[31mb`tcd cafe`u{301}$"
    }
}

Describe 'Invoke-Wsl' {
    BeforeAll {
        # Stub so Mock has a command to replace on hosts without WSL.
        function wsl.exe { }
    }

    It 'returns UTF-16 output without NULs, with the exit code' {
        Mock wsl.exe { $global:LASTEXITCODE = 3; "w`0s`0l`0:`0 `0e`0r`0r`0o`0r`0" }
        $result = Invoke-Wsl @('--manage', 'archlinux', '--compact')
        $result.Output | Should -Be 'wsl: error'
        $result.ExitCode | Should -Be 3
    }
}

Describe 'wsl-compact.ps1' {
    BeforeEach {
        $script:savedLocalAppData = $env:LOCALAPPDATA
        $env:LOCALAPPDATA = Join-Path $TestDrive ([guid]::NewGuid())
        $script:log = Join-Path $env:LOCALAPPDATA 'dotfiles\logs\wsl-compact.log'
        $script:distro = "no-such-distro-$([guid]::NewGuid())"
    }
    AfterEach { $env:LOCALAPPDATA = $script:savedLocalAppData }

    It 'logs a FAILED line and exits 1 for a distro that is not installed' {
        & $script:scriptPath -Distro $script:distro -Force 6>$null
        $LASTEXITCODE | Should -Be 1
        Get-Content -LiteralPath $script:log | Should -Match "  FAILED: disk file for distro '$script:distro' not found$"
    }

    It 'does nothing within the interval after the last compaction' {
        $stamp = Join-Path $env:LOCALAPPDATA "dotfiles\state\wsl-compact-$script:distro.txt"
        New-Item -ItemType Directory -Force -Path (Split-Path $stamp) | Out-Null
        Set-Content -LiteralPath $stamp -Value (Get-Date).AddDays(-1).ToString('o', [Globalization.CultureInfo]::InvariantCulture)
        & $script:scriptPath -Distro $script:distro 6>$null
        $LASTEXITCODE | Should -Be 0
        Test-Path -LiteralPath $script:log | Should -BeFalse
    }
}
