#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.5.0' }

# Tests for the finding logic of windows/health-check.ps1: Select-LinkFindings, Get-LogFindings,
# Get-TaskFindings, Get-PinnedWslNatNetwork and Get-WslNatFindings. Only these function definitions (and their
# helpers) are loaded; the script body is not run.

BeforeAll {
    $scriptPath = Join-Path $PSScriptRoot '..\windows\health-check.ps1'
    $tokens = $null; $errors = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseFile(
        (Resolve-Path $scriptPath).Path, [ref]$tokens, [ref]$errors)
    $topLevel = $ast.EndBlock.Statements |
        Where-Object { $_ -is [System.Management.Automation.Language.FunctionDefinitionAst] }

    foreach ($name in 'Limit-Text', 'Select-LinkFindings', 'Get-LogFindings', 'Get-TaskFindings',
                     'Get-PinnedWslNatNetwork', 'Get-WslNatFindings') {
        $def = $topLevel | Where-Object Name -eq $name | Select-Object -First 1
        if (-not $def) { throw "Function '$name' not found at top level of $scriptPath" }
        . ([scriptblock]::Create($def.Extent.Text))
    }
}

Describe 'Select-LinkFindings' {
    It 'returns nothing for clean output and exit code 0' {
        $out = @('[ok] ~/.bashrc -> shell/bashrc', '[ok] ~/.vimrc -> editor/vim/vimrc', '')
        @(Select-LinkFindings $out 0 'links') | Should -HaveCount 0
    }

    It 'reports [would] and [fail] lines with the prefix, trimmed' {
        $out = @(
            '[ok] ~/.bashrc -> shell/bashrc'
            '  [would] link ~/.vimrc -> editor/vim/vimrc  '
            '[fail] ~/.gitconfig: is a regular file'
        )
        $found = @(Select-LinkFindings $out 1 'arch links')
        $found | Should -HaveCount 2
        $found[0] | Should -Be 'arch links: [would] link ~/.vimrc -> editor/vim/vimrc'
        $found[1] | Should -Be 'arch links: [fail] ~/.gitconfig: is a regular file'
    }

    It 'splits a multi-line string into lines' {
        $found = @(Select-LinkFindings @("[ok] a`r`n[would] link b`n[ok] c") 0 'links')
        $found | Should -Be @('links: [would] link b')
    }

    It 'ignores a [would] or [fail] tag that is not at the start of the line' {
        @(Select-LinkFindings @('note: [would] appears mid-line', '[okay] [fail]') 0 'links') | Should -HaveCount 0
    }

    It 'reports a crash with no [fail] line through its exit code and output' {
        $out = @('Traceback (most recent call last):', '', 'FileNotFoundError: link_maker.py')
        $found = @(Select-LinkFindings $out 2 'arch links')
        $found | Should -HaveCount 1
        $found[0] | Should -Be 'arch links: link_maker.py exited 2: Traceback (most recent call last): FileNotFoundError: link_maker.py'
    }

    It 'reports a crash with no output at all' {
        @(Select-LinkFindings @() 1 'links') | Should -Be @('links: link_maker.py exited 1: ')
    }

    It 'shortens long crash output to 240 characters' {
        $found = @(Select-LinkFindings @('x' * 500) 1 'links')
        $found[0] | Should -BeLike 'links: link_maker.py exited 1: *...'
        $found[0].Length | Should -Be ('links: link_maker.py exited 1: '.Length + 240)
    }

    It 'does not add the exit-code finding when a [fail] line explains it' {
        @(Select-LinkFindings @('[fail] ~/.bashrc: exists') 1 'links') | Should -Be @('links: [fail] ~/.bashrc: exists')
    }
}

Describe 'Get-LogFindings' {
    BeforeEach {
        $script:savedLocalAppData = $env:LOCALAPPDATA
        $env:LOCALAPPDATA = Join-Path $TestDrive ([guid]::NewGuid())
        $script:logDir = Join-Path $env:LOCALAPPDATA 'dotfiles\logs'
        New-Item -ItemType Directory -Path $script:logDir | Out-Null
    }
    AfterEach { $env:LOCALAPPDATA = $script:savedLocalAppData }

    It 'reports FAILED lines newer than the cutoff, with the log name' {
        Set-Content -LiteralPath (Join-Path $script:logDir 'wsl-compact.log') -Value @(
            '2026-11-01 03:00:00  FAILED: too old'
            '2026-12-01 03:00:00  compacted 12.0 GB -> 8.0 GB'
            '2026-12-02 03:00:00  FAILED: Optimize-VHD: access denied  '
        )
        $found = @(Get-LogFindings ([datetime]'2026-11-30'))
        $found | Should -Be @('log wsl-compact.log: 2026-12-02 03:00:00 FAILED: Optimize-VHD: access denied')
    }

    It 'excludes a line stamped exactly at the cutoff' {
        Set-Content -LiteralPath (Join-Path $script:logDir 'a.log') -Value '2026-12-01 00:00:00  FAILED: boundary'
        @(Get-LogFindings ([datetime]'2026-12-01')) | Should -HaveCount 0
    }

    It 'ignores health-check.log, non-.log files and lines without a timestamp' {
        Set-Content -LiteralPath (Join-Path $script:logDir 'health-check.log') -Value '2026-12-02 03:00:00  FAILED: self'
        Set-Content -LiteralPath (Join-Path $script:logDir 'notes.txt') -Value '2026-12-02 03:00:00  FAILED: not a log'
        Set-Content -LiteralPath (Join-Path $script:logDir 'b.log') -Value @('FAILED without a stamp', '  2026-12-02 03:00:00  FAILED: indented')
        @(Get-LogFindings ([datetime]'2026-11-30')) | Should -HaveCount 0
    }

    It 'returns nothing when no log has a FAILED line' {
        Set-Content -LiteralPath (Join-Path $script:logDir 'c.log') -Value '2026-12-02 03:00:00  deleted 3 files'
        @(Get-LogFindings ([datetime]'2026-11-30')) | Should -HaveCount 0
    }
}

Describe 'Get-TaskFindings' {
    BeforeAll {
        # Stubs so Mock has commands to replace on hosts without the ScheduledTasks module.
        function Get-ScheduledTask { param($TaskName, $ErrorAction) }
        function Get-ScheduledTaskInfo { param($TaskName) }
    }

    It 'returns nothing when both tasks succeeded, have not run yet or are running' -ForEach @(
        @{ Codes = @{ NvidiaCacheClean = 0; WslCompact = 0 } }
        @{ Codes = @{ NvidiaCacheClean = 267011; WslCompact = 267009 } }
    ) {
        $script:codes = $Codes
        Mock Get-ScheduledTask { [pscustomobject]@{ TaskName = $TaskName } }
        Mock Get-ScheduledTaskInfo { [pscustomobject]@{ LastTaskResult = [uint32]$script:codes[$TaskName] } }
        @(Get-TaskFindings) | Should -HaveCount 0
    }

    It 'reports a failing result code in hex and decimal' {
        Mock Get-ScheduledTask { [pscustomobject]@{ TaskName = $TaskName } }
        Mock Get-ScheduledTaskInfo { [pscustomobject]@{ LastTaskResult = [uint32]1 } } -ParameterFilter { $TaskName -eq 'WslCompact' }
        Mock Get-ScheduledTaskInfo { [pscustomobject]@{ LastTaskResult = [uint32]0 } } -ParameterFilter { $TaskName -eq 'NvidiaCacheClean' }
        @(Get-TaskFindings) | Should -Be @('task WslCompact: last result 0x1 (1)')
    }

    It 'reports an HRESULT code such as E_ACCESSDENIED' {
        # LastTaskResult is a UInt32, as Get-ScheduledTaskInfo returns it.
        Mock Get-ScheduledTask { [pscustomobject]@{ TaskName = $TaskName } }
        Mock Get-ScheduledTaskInfo { [pscustomobject]@{ LastTaskResult = [uint32]2147942405 } }
        @(Get-TaskFindings) | Should -Be @(
            'task NvidiaCacheClean: last result 0x80070005 (2147942405)'
            'task WslCompact: last result 0x80070005 (2147942405)'
        )
    }

    It 'reports a task that is not registered without reading its result' {
        Mock Get-ScheduledTask { $null } -ParameterFilter { $TaskName -eq 'NvidiaCacheClean' }
        Mock Get-ScheduledTask { [pscustomobject]@{ TaskName = $TaskName } } -ParameterFilter { $TaskName -eq 'WslCompact' }
        Mock Get-ScheduledTaskInfo { [pscustomobject]@{ LastTaskResult = [uint32]0 } }
        @(Get-TaskFindings) | Should -Be @('task NvidiaCacheClean: not registered')
        Should -Invoke Get-ScheduledTaskInfo -Times 1 -Exactly -ParameterFilter { $TaskName -eq 'WslCompact' }
        Should -Invoke Get-ScheduledTaskInfo -Times 0 -Exactly -ParameterFilter { $TaskName -eq 'NvidiaCacheClean' }
    }
}

Describe 'Get-PinnedWslNatNetwork' {
    It 'reads the range from apply.ps1' {
        Get-PinnedWslNatNetwork (Resolve-Path (Join-Path $PSScriptRoot '..\windows\apply.ps1')).Path |
            Should -Match '^\d+\.\d+\.\d+\.\d+/\d+$'
    }

    It 'returns nothing when the script does not assign it' {
        $file = Join-Path $TestDrive 'other.ps1'
        Set-Content -LiteralPath $file -Value '$WslMemory = ''6GB''; Write-Host $WslNatNetwork'
        Get-PinnedWslNatNetwork $file | Should -BeNullOrEmpty
    }
}

Describe 'Get-WslNatFindings' {
    BeforeEach {
        $script:key = "TestRegistry:\$([guid]::NewGuid())"
        New-Item -Path $script:key | Out-Null
    }

    It 'returns nothing when the registry holds the pinned range' {
        Set-ItemProperty -LiteralPath $script:key -Name NatNetwork -Value '172.29.144.0/20'
        @(Get-WslNatFindings '172.29.144.0/20' $script:key) | Should -HaveCount 0
    }

    It 'reports another range' {
        Set-ItemProperty -LiteralPath $script:key -Name NatNetwork -Value '172.17.144.0/20'
        @(Get-WslNatFindings '172.29.144.0/20' $script:key) |
            Should -Be @("wsl nat: NatNetwork is 172.17.144.0/20, expected 172.29.144.0/20; run 'wsl --shutdown', then '.\apply.ps1 -Modules wsl' elevated")
    }

    It 'reports a key without the NatNetwork value' {
        @(Get-WslNatFindings '172.29.144.0/20' $script:key) | Should -BeLike 'wsl nat: NatNetwork is not set, expected 172.29.144.0/20;*'
    }

    It 'returns nothing when WSL is not installed' {
        @(Get-WslNatFindings '172.29.144.0/20' "$script:key\missing") | Should -HaveCount 0
    }

    It 'reports a missing pinned range instead of comparing against nothing' {
        @(Get-WslNatFindings '' $script:key) | Should -Be @('wsl nat: $WslNatNetwork not found in apply.ps1')
    }
}
