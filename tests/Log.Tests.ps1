#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.5.0' }

# Tests for windows/log.ps1, the Write-Log shared by the scheduled scripts.

BeforeAll {
    . (Join-Path $PSScriptRoot '..\windows\log.ps1')
}

Describe 'Write-Log' {
    BeforeEach { $Log = Join-Path $TestDrive "$([guid]::NewGuid())\task.log" }

    It 'writes one stamped line, creating the log folder' {
        Write-Log 'compacted archlinux: 12.00 GB -> 8.00 GB' 6>$null
        $lines = @(Get-Content -LiteralPath $Log)
        $lines | Should -HaveCount 1
        $lines[0] | Should -Match '^\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}  compacted archlinux: 12.00 GB -> 8.00 GB$'
    }

    It 'appends to an existing log' {
        Write-Log 'first' 6>$null
        Write-Log 'second' 6>$null
        $lines = @(Get-Content -LiteralPath $Log)
        $lines | Should -HaveCount 2
        $lines[1] | Should -Match '  second$'
    }

    It 'prints the stamped line to the host' {
        $printed = Write-Log 'deleted grd-1 (1.0, 3.00 GB)' 6>&1
        "$printed" | Should -Match '^\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}  deleted grd-1 \(1\.0, 3\.00 GB\)$'
    }

    It 'trims surrounding spaces' {
        Write-Log '   keep    grd-1   ' 6>$null
        Get-Content -LiteralPath $Log | Should -Match '\d  keep    grd-1$'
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

    It 'prints but writes nothing under -WhatIf' {
        $WhatIfPreference = $true
        $printed = Write-Log 'deleted grd-1' 6>&1
        "$printed" | Should -Match '  deleted grd-1$'
        Test-Path -LiteralPath (Split-Path -Parent $Log) | Should -BeFalse
    }
}

Describe 'scheduled scripts' {
    It '<_> dot-sources log.ps1 and defines no Write-Log of its own' -ForEach 'health-check.ps1', 'nvidia-cache-clean.ps1', 'wsl-compact.ps1' {
        $path = Join-Path $PSScriptRoot "..\windows\$_"
        $tokens = $null; $errors = $null
        $ast = [System.Management.Automation.Language.Parser]::ParseFile((Resolve-Path $path).Path, [ref]$tokens, [ref]$errors)
        $errors | Should -HaveCount 0
        $ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Write-Log' }, $true) |
            Should -HaveCount 0
        (Get-Content -LiteralPath $path -Raw) | Should -Match "(?m)^\. \(Join-Path \`$PSScriptRoot 'log\.ps1'\)\r?$"
    }
}
