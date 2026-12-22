#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.5.0' }

# Tests for the checks in windows/checks/ and for how windows/health-check.ps1 runs them. The script body is not run:
# only Invoke-Check and the $Checks table are taken from it.

BeforeAll {
    $script:windowsDir = (Resolve-Path (Join-Path $PSScriptRoot '..\windows')).Path
    . (Join-Path $script:windowsDir 'log.ps1')
    foreach ($file in Get-ChildItem (Join-Path $script:windowsDir 'checks') -Filter '*.ps1') { . $file.FullName }
    $script:runner = [System.Management.Automation.Language.Parser]::ParseFile(
        (Join-Path $script:windowsDir 'health-check.ps1'), [ref]$null, [ref]$null).EndBlock.Statements
    $def = $script:runner | Where-Object { $_ -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $_.Name -eq 'Invoke-Check' }
    . ([scriptblock]::Create($def.Extent.Text))
}

Describe 'Invoke-Check' {
    BeforeAll { $ErrorActionPreference = 'Stop' }  # as in health-check.ps1

    It 'returns the findings of a check' {
        @(Invoke-Check 'a' { 'one'; 'two' }) | Should -Be @('one', 'two')
    }

    It 'returns nothing for a check without findings' {
        @(Invoke-Check 'a' { }) | Should -HaveCount 0
    }

    It 'turns an exception into a finding after those already returned' {
        @(Invoke-Check 'a' { 'one'; throw 'broken'; 'two' }) | Should -Be @('one', 'check a: stopped by an error: broken')
    }

    It 'turns a cmdlet error into a finding' {
        @(Invoke-Check 'a' { Get-Item -LiteralPath (Join-Path $TestDrive 'missing') }) | Should -BeLike 'check a: stopped by an error: *missing*'
    }
}

Describe 'windows/checks' {
    BeforeAll {
        $script:files = @(Get-ChildItem (Join-Path $script:windowsDir 'checks') -Filter '*.ps1')
        $table = $script:runner | Where-Object { $_ -is [System.Management.Automation.Language.AssignmentStatementAst] -and "$($_.Left)" -eq '$Checks' }
        $script:names = @($table.Find({ $args[0] -is [System.Management.Automation.Language.HashtableAst] }, $true).KeyValuePairs |
            ForEach-Object { $_.Item1.Value })
    }

    It 'has one file for each check that health-check.ps1 runs' {
        ($script:files.BaseName | Sort-Object) | Should -Be ($script:names | Sort-Object)
    }

    It 'has the first line of each file in windows/README.md' {
        $readme = Get-Content (Join-Path $script:windowsDir 'README.md') -Encoding UTF8
        foreach ($file in $script:files) {
            $summary = (Get-Content $file.FullName -TotalCount 1) -replace '^# '
            $readme | Should -Contain "| ``$($file.BaseName)`` | $summary |"
        }
    }

    It 'is ASCII, which Windows PowerShell 5.1 needs' {
        foreach ($file in $script:files) { Get-Content $file.FullName -Raw | Should -Not -Match '[^\x00-\x7F]' }
    }
}

Describe 'Get-EncryptionFindings' {
    BeforeEach {
        $script:key = "TestRegistry:\$([guid]::NewGuid())"
        New-Item -Path $script:key | Out-Null
        Set-ItemProperty -LiteralPath $script:key -Name UEFISecureBootEnabled -Value 1
        Mock Get-BitLockerProtection { 1 }
    }

    It 'returns nothing when BitLocker and Secure Boot are on' {
        @(Get-EncryptionFindings $script:key) | Should -HaveCount 0
    }

    It 'reports BitLocker protection in any other state' -ForEach @(@{ State = 0 }, @{ State = 2 }, @{ State = 5 }) {
        Mock Get-BitLockerProtection { $State }
        @(Get-EncryptionFindings $script:key) | Should -BeLike "encryption: BitLocker protection of C: is off or suspended (state $State);*"
    }

    It 'reports a BitLocker state that cannot be read' {
        Mock Get-BitLockerProtection { }
        @(Get-EncryptionFindings $script:key) | Should -BeLike '*(state not readable)*'
    }

    It 'reports Secure Boot turned off' {
        Set-ItemProperty -LiteralPath $script:key -Name UEFISecureBootEnabled -Value 0
        @(Get-EncryptionFindings $script:key) | Should -Be @('encryption: Secure Boot is off; turn it on in the UEFI settings')
    }

    It 'reports a PC without Secure Boot' {
        @(Get-EncryptionFindings "$script:key\missing") | Should -BeLike 'encryption: Secure Boot is off;*'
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

Describe 'Get-StaleVmFindings' {
    BeforeAll {
        # Stands in for VBoxManage.exe: answers 'list vms' and 'showvminfo' from $script:vms.
        $script:fake = {
            if ($args[0] -eq 'list') {
                $global:LASTEXITCODE = $script:listExit
                if ($script:listExit -ne 0) { return 'VBoxManage: error: failed to list' }
                foreach ($vm in $script:vms) { "`"$($vm.Name)`" {$($vm.Uuid)}" }
                return
            }
            $vm = $script:vms | Where-Object Uuid -eq $args[1]
            if ($vm.InfoExit) { $global:LASTEXITCODE = $vm.InfoExit; return 'VBoxManage: error: no access' }
            $global:LASTEXITCODE = 0
            "name=`"$($vm.Name)`""
            "CfgFile=`"$(Join-Path $vm.Dir "$($vm.Name).vbox")`""
            "VMState=`"$($vm.State)`""
            if ($vm.Change) { "VMStateChangeTime=`"$($vm.Change)`"" }
            '"SATA-0-0"="none"'
        }
        $script:now = [datetime]::SpecifyKind([datetime]'2026-12-01T12:00:00', [DateTimeKind]::Utc).ToLocalTime()
        function New-Vm([string]$Name, [string]$State, [string]$Change, [long]$Bytes = 0, [int]$InfoExit = 0) {
            $dir = Join-Path $TestDrive ([guid]::NewGuid())
            New-Item -ItemType Directory -Path $dir | Out-Null
            $f = [IO.File]::Create((Join-Path $dir 'disk.vdi')); $f.SetLength($Bytes); $f.Dispose()
            @{ Name = $Name; Uuid = [guid]::NewGuid().ToString(); State = $State; Change = $Change; Dir = $dir; InfoExit = $InfoExit }
        }
    }
    BeforeEach { $script:listExit = 0 }

    It 'reports a VM powered off for longer than the limit, with its size and delete command' {
        $script:vms = @(New-Vm 'mint lab' 'poweroff' '2026-09-04T22:46:35.000000000' 512MB)
        $local = [datetime]::SpecifyKind([datetime]'2026-09-04T22:46:35', [DateTimeKind]::Utc).ToLocalTime()
        @(Get-StaleVmFindings 60 $script:fake $script:now) | Should -Be @(
            ("vm mint lab: poweroff since {0:yyyy-MM-dd}, {1:N1} GB; if unused, run 'VBoxManage unregistervm `"mint lab`" --delete'" -f $local, 0.5)
        )
    }

    It 'reports a VM stopped exactly the limit ago and ignores one stopped a day later' {
        $script:vms = @(
            New-Vm 'edge' 'poweroff' '2026-10-02T12:00:00.000000000'
            New-Vm 'inside' 'poweroff' '2026-10-03T12:00:00.000000000'
        )
        $found = @(Get-StaleVmFindings 60 $script:fake $script:now)
        $found | Should -HaveCount 1
        $found[0] | Should -BeLike 'vm edge: poweroff since *'
    }

    It 'reports aborted and saved VMs too' {
        $script:vms = @(
            New-Vm 'a' 'aborted' '2026-09-01T00:00:00.000000000'
            New-Vm 's' 'saved' '2026-09-01T00:00:00.000000000'
        )
        $found = @(Get-StaleVmFindings 60 $script:fake $script:now)
        $found | Should -HaveCount 2
        $found[0] | Should -BeLike 'vm a: aborted since *'
        $found[1] | Should -BeLike 'vm s: saved since *'
    }

    It 'ignores a VM stopped more recently than the limit' {
        $script:vms = @(New-Vm 'recent' 'poweroff' '2026-11-20T00:00:00.000000000')
        @(Get-StaleVmFindings 60 $script:fake $script:now) | Should -HaveCount 0
    }

    It 'ignores a running or paused VM whatever its state change time' {
        $script:vms = @(
            New-Vm 'busy' 'running' '2026-01-01T00:00:00.000000000'
            New-Vm 'held' 'paused' '2026-01-01T00:00:00.000000000'
        )
        @(Get-StaleVmFindings 60 $script:fake $script:now) | Should -HaveCount 0
    }

    It 'skips a VM without a readable state change time' {
        $script:vms = @(New-Vm 'odd' 'poweroff' $null)
        @(Get-StaleVmFindings 60 $script:fake $script:now) | Should -HaveCount 0
    }

    It 'reports a failed VM list' {
        $script:listExit = 1
        @(Get-StaleVmFindings 60 $script:fake $script:now) | Should -Be @('vm: VBoxManage list vms exited 1: VBoxManage: error: failed to list')
    }

    It 'reports a VM whose details cannot be read and still checks the others' {
        $script:vms = @(
            New-Vm 'locked' 'poweroff' '2026-01-01T00:00:00.000000000' -InfoExit 1
            New-Vm 'old' 'poweroff' '2026-01-01T00:00:00.000000000'
        )
        $found = @(Get-StaleVmFindings 60 $script:fake $script:now)
        $found[0] | Should -Be 'vm locked: VBoxManage showvminfo exited 1'
        $found[1] | Should -BeLike 'vm old: poweroff since *'
    }

    It 'returns nothing when VirtualBox is not installed' {
        @(Get-StaleVmFindings 60 (Join-Path $TestDrive 'missing\VBoxManage.exe') $script:now) | Should -HaveCount 0
    }
}

Describe 'Clone checks' {
    BeforeAll {
        function Invoke-Git { $out = & git -c user.name=t -c user.email=t@example.invalid @args 2>&1; if ($LASTEXITCODE) { throw "git $args`: $out" }; $out }
        function Add-Commit([string]$Dir) { Invoke-Git -C $Dir commit --quiet --allow-empty -m ([guid]::NewGuid()) }
    }
    BeforeEach {
        $root = Join-Path $TestDrive ([guid]::NewGuid())
        $script:origin = Join-Path $root 'origin.git'; $script:clone = Join-Path $root 'clone'; $script:other = Join-Path $root 'other'
        Invoke-Git init --quiet --bare -b main $script:origin
        Invoke-Git init --quiet -b main $script:clone
        Add-Commit $script:clone
        Invoke-Git -C $script:clone remote add origin $script:origin
        Invoke-Git -C $script:clone push --quiet -u origin main
        Invoke-Git clone --quiet $script:origin $script:other
    }

    It 'returns nothing for a clean clone in step with origin' {
        @(Get-CloneFindings $script:clone 'mine') | Should -HaveCount 0
    }

    It 'reports a missing clone' {
        @(Get-CloneFindings "$script:clone-gone" 'mine') | Should -Be @("clone mine: not found at $script:clone-gone")
    }

    It 'reports unpushed commits' {
        Add-Commit $script:clone; Add-Commit $script:clone
        @(Get-CloneFindings $script:clone 'mine') | Should -Be @('clone mine: 2 commit(s) ahead of origin/main')
    }

    It 'fetches, so it reports commits pushed from another clone' {
        Add-Commit $script:other; Invoke-Git -C $script:other push --quiet origin main
        @(Get-CloneFindings $script:clone 'mine') | Should -Be @('clone mine: 1 commit(s) behind origin/main')
    }

    It 'reports a diverged clone as ahead and behind' {
        Add-Commit $script:other; Invoke-Git -C $script:other push --quiet origin main
        Add-Commit $script:clone
        @(Get-CloneFindings $script:clone 'mine') | Should -Be @(
            'clone mine: 1 commit(s) ahead of origin/main', 'clone mine: 1 commit(s) behind origin/main')
    }

    It 'reports changed and untracked files' {
        Set-Content (Join-Path $script:clone 'new.txt') 'x'
        @(Get-CloneFindings $script:clone 'mine') | Should -Be @('clone mine: 1 uncommitted change(s)')
    }

    It 'reports a failed fetch and still compares with the last known origin/main' {
        Add-Commit $script:clone
        Remove-Item -LiteralPath $script:origin -Recurse -Force
        $found = @(Get-CloneFindings $script:clone 'mine')
        $found | Should -HaveCount 2
        $found[0] | Should -BeLike 'clone mine: git fetch exited 128: *'
        $found[1] | Should -Be 'clone mine: 1 commit(s) ahead of origin/main'
    }

    It 'compares a commit of another clone' {
        $commit = Invoke-Git -C $script:clone rev-parse HEAD
        @(Compare-CloneHead $script:clone $commit 'arch') | Should -HaveCount 0
        Add-Commit $script:clone; Invoke-Git -C $script:clone push --quiet origin main
        @(Compare-CloneHead $script:clone $commit 'arch') | Should -Be @('clone arch: 1 commit(s) behind origin/main')
    }

    It 'reports a commit that was never pushed' {
        Add-Commit $script:other
        $commit = Invoke-Git -C $script:other rev-parse HEAD
        @(Compare-CloneHead $script:clone $commit 'arch') | Should -Be @("clone arch: HEAD $commit is not on origin/main; push it")
    }
}

Describe 'Get-ArchStatusFindings' {
    BeforeAll {
        $script:nowOffset = [DateTimeOffset]'2026-12-20T12:00:00Z'
        $script:epoch = $script:nowOffset.ToUnixTimeSeconds()
        function Get-Findings([string[]]$Lines) {
            $file = Join-Path $TestDrive 'arch-status.txt'
            Set-Content -LiteralPath $file -Value $Lines
            @(Get-ArchStatusFindings $file 'repo' -Now $script:nowOffset.LocalDateTime)
        }
        function New-Status([long]$Age = 0, [long]$SuccessAge = 1, [string[]]$Extra = @(), [int]$LinkExit = 0, [int]$Dirty = 0) {
            $written = $script:epoch - $Age * 86400
            @("generated=$written", 'head=abc', "dirty=$Dirty", "job=fstrim.service $($written - $SuccessAge * 86400) 1") + $Extra + "link_exit=$LinkExit"
        }
    }
    BeforeEach { Mock Compare-CloneHead { } }

    It 'returns nothing for a healthy status' {
        Get-Findings (New-Status -Extra 'link=[current]   ~/.bashrc') | Should -HaveCount 0
    }

    It 'reports a missing file' {
        @(Get-ArchStatusFindings (Join-Path $TestDrive 'none.txt') 'repo') | Should -BeLike 'arch: no status file;*'
    }

    It 'reports an incomplete file' -ForEach @(@{ Lines = @('') }, @{ Lines = @('generated=1', 'head=abc') }, @{ Lines = @('garbage') }) {
        Get-Findings $Lines | Should -BeLike 'arch: status file * is incomplete'
    }

    It 'accepts a status 14 days old and reports one of 15' {
        Get-Findings (New-Status -Age 14) | Should -HaveCount 0
        Get-Findings (New-Status -Age 15) | Should -BeLike 'arch: status last written *, over 14 days ago'
    }

    It 'accepts a job that succeeded 15 days before the status and reports one of 16' {
        Get-Findings (New-Status -SuccessAge 15) | Should -HaveCount 0
        Get-Findings (New-Status -SuccessAge 16) | Should -BeLike 'arch: fstrim.service last succeeded *, over 15 days before the status'
    }

    It 'gives a job without a success 15 days from when recording started' {
        Get-Findings (New-Status -Extra "job=paccache.service 0 $($script:epoch - 15 * 86400)") | Should -HaveCount 0
        Get-Findings (New-Status -Extra "job=paccache.service 0 $($script:epoch - 16 * 86400)") |
            Should -BeLike 'arch: paccache.service has not succeeded since *, when recording started'
    }

    It 'reports a job whose successes are not recorded' {
        Get-Findings (New-Status -Extra 'job=paccache.service 0 0') | Should -BeLike 'arch: successes of paccache.service are not recorded;*'
    }

    It 'reports failed units, link drift and uncommitted changes' {
        Get-Findings (New-Status -Dirty 3 -LinkExit 1 -Extra 'failed=a.service loaded failed failed A', 'failed=b.service loaded failed failed B',
            'link=[current]   ~/.exrc', 'link=[would]     link ~/.vim -> x=y') | Should -Be @(
            'arch: failed unit a.service loaded failed failed A'
            'arch: failed unit b.service loaded failed failed B'
            'arch links: [would]     link ~/.vim -> x=y'
            'clone arch: 3 uncommitted change(s)')
    }

    It 'compares the HEAD of the Arch clone' {
        Mock Compare-CloneHead { 'clone arch: 1 commit(s) behind origin/main' } -ParameterFilter { $Commit -eq 'abc' -and $Name -eq 'arch' }
        Get-Findings (New-Status) | Should -Be 'clone arch: 1 commit(s) behind origin/main'
    }
}
