# Utility functions
# ----------------------------------------------------------
function Add-LineNumber {
  param(
    [Parameter(ValueFromPipeline=$true)]
    [object]$InputObject
  )

  begin { $i = 0 }

  process {
    "{0,6}: {1}" -f $i++, $InputObject
  }
}

function Expand-WrappedText {
    # Joins hard-wrapped lines into paragraphs; keeps blank lines, numbered and bulleted items.
    # Piped strings (e.g. Get-Clipboard, one string per line) are collected and joined as one text,
    # so 'Text' is the default set; piped files still bind to -Path through FullName.
    [CmdletBinding(DefaultParameterSetName = 'Text')]
    param (
        [Parameter(Mandatory, Position = 0, ParameterSetName = 'Path', ValueFromPipelineByPropertyName)]
        [Alias('FullName')]
        [string]$Path,

        [Parameter(Mandatory, ParameterSetName = 'Text', ValueFromPipeline)]
        [AllowEmptyString()]
        [string[]]$Text
    )

    begin {
        # Line breaks are normalized to LF first: with CRLF, a lookbehind for '\r?\n' can match the LF of a
        # blank line's CRLF and swallow the paragraph break.
        $pattern = '(?<!\n)\n(?!\n|\d+\.|\s*[-*•])\s*'
        $lines = [System.Collections.Generic.List[string]]::new()
    }

    process {
        if ($PSCmdlet.ParameterSetName -eq 'Path') {
            ([string](Get-Content -LiteralPath $Path -Raw) -replace '\r\n', "`n" -replace $pattern, ' ').TrimEnd()
        } else {
            $lines.AddRange($Text)
        }
    }

    end {
        if ($lines.Count) { (($lines -join "`n") -replace '\r\n', "`n" -replace $pattern, ' ').TrimEnd() }
    }
}

function Set-ClipboardHtml {
    # Copies HTML as rich text (CF_HTML), so Teams, Outlook and Word paste it formatted.
    # Set-Clipboard only sets plain text, which those apps paste as literal tags.
    # -PlainText is what plain-text targets (terminals, Notepad) get; it defaults to the HTML itself.
    param (
        [Parameter(Mandatory, ValueFromPipeline)]
        [AllowEmptyString()]
        [string[]]$Html,

        [string]$PlainText
    )

    begin { $parts = [System.Collections.Generic.List[string]]::new() }
    process { $parts.AddRange($Html) }

    end {
        Add-Type -AssemblyName System.Windows.Forms
        $fragment = $parts -join "`n"
        $pre, $post = '<html><body><!--StartFragment-->', '<!--EndFragment--></body></html>'
        $header = "Version:0.9`r`nStartHTML:{0:D10}`r`nEndHTML:{1:D10}`r`nStartFragment:{2:D10}`r`nEndFragment:{3:D10}`r`n"
        # Offsets are UTF-8 byte counts; the header length is fixed by the D10 padding.
        $utf8 = [System.Text.UTF8Encoding]::new($false)
        $startHtml = $utf8.GetByteCount(($header -f 0, 0, 0, 0))
        $startFragment = $startHtml + $utf8.GetByteCount($pre)
        $endFragment = $startFragment + $utf8.GetByteCount($fragment)
        $endHtml = $endFragment + $utf8.GetByteCount($post)
        $cfHtml = ($header -f $startHtml, $endHtml, $startFragment, $endFragment) + $pre + $fragment + $post

        $data = [System.Windows.Forms.DataObject]::new()
        # A stream is written as raw bytes, so accented text stays valid UTF-8.
        $data.SetData([System.Windows.Forms.DataFormats]::Html, [System.IO.MemoryStream]::new($utf8.GetBytes($cfHtml)))
        $data.SetData([System.Windows.Forms.DataFormats]::UnicodeText, $(if ($PlainText) { $PlainText } else { $fragment }))
        [System.Windows.Forms.Clipboard]::SetDataObject($data, $true)
    }
}

function ConvertFrom-BoxTable {
    # Rewrites box-drawn tables (as terminals such as Claude Code render Markdown tables, and as they land
    # in the clipboard) back into Markdown pipe tables. A cell wrapped over several lines is joined with
    # spaces. The first row becomes the header. Other text passes through unchanged.
    param ([Parameter(Mandatory)] [AllowEmptyString()] [string]$Text)

    $out = [System.Collections.Generic.List[string]]::new()
    $rows = $null; $row = $null
    function Add-Row { if ($row) { $rows.Add(@($row | ForEach-Object { (($_ -join ' ').Trim()) -replace '\|', '\|' })) } }
    function Add-Table {
        if (-not $rows -or -not $rows.Count) { return }
        $out.Add('| ' + ($rows[0] -join ' | ') + ' |')
        $out.Add('|' + ((1..$rows[0].Count | ForEach-Object { ' --- ' }) -join '|') + '|')
        # Index, not the pipeline: piping a single remaining row would unroll it into its cells.
        for ($i = 1; $i -lt $rows.Count; $i++) { $out.Add('| ' + ($rows[$i] -join ' | ') + ' |') }
    }

    foreach ($line in $Text -split '\r?\n') {
        $t = $line.Trim()
        if ($t -match '^[┌╭]') { $rows = [System.Collections.Generic.List[object]]::new(); $row = $null; continue }
        if ($null -eq $rows) { $out.Add($line); continue }
        if ($t -match '^[├└╰]') {
            Add-Row; $row = $null
            if ($t -match '^[└╰]') { Add-Table; $rows = $null }
            continue
        }
        if ($t -match '^│') {
            $cells = $t.Trim('│') -split '│'
            if (-not $row) { $row = @(foreach ($c in $cells) { , [System.Collections.Generic.List[string]]::new() }) }
            for ($i = 0; $i -lt [Math]::Min($cells.Count, $row.Count); $i++) {
                if ($cells[$i].Trim()) { $row[$i].Add($cells[$i].Trim()) }
            }
        }
    }
    if ($rows) { Add-Row; Add-Table }  # unterminated table (partial copy): keep what was read
    $out -join "`n"
}

function ConvertTo-PasteHtml {
    # Markdown to HTML for pasting into Teams. Two differences from ConvertFrom-Markdown:
    # - Raw HTML is disabled, so a placeholder such as <data> stays visible text instead of an unknown tag
    #   the editor drops.
    # - Teams shows <p> with no margin and marks a blank line as an empty paragraph, so one is inserted
    #   between top-level blocks; otherwise paragraphs run together.
    # Markdig ships with PowerShell 7 and is loaded on first use of ConvertFrom-Markdown.
    param ([Parameter(Mandatory)] [AllowEmptyString()] [string]$Markdown)

    if (-not ('Markdig.Markdown' -as [type])) { $null = '' | ConvertFrom-Markdown }
    $builder = [Markdig.MarkdownExtensions]::UseAdvancedExtensions([Markdig.MarkdownPipelineBuilder]::new())
    $pipeline = [Markdig.MarkdownExtensions]::DisableHtml($builder).Build()
    $html = [Markdig.Markdown]::ToHtml($Markdown, $pipeline)
    $html -replace '(</(?:p|ul|ol|table|pre|blockquote|h\d)>)\n(?=<(?:p|ul|ol|table|pre|blockquote|h\d)[ >])', "`$1`n<p>&nbsp;</p>`n"
}

function Copy-MarkdownAsHtml {
    # Copies Markdown to the clipboard as rich text, ready to paste into Teams or Outlook.
    # Source: a file (-Path, or piped Get-Item/Get-ChildItem) or piped text (e.g. `gcb | Copy-MarkdownAsHtml`).
    # Draft note files keep agent-facing context above a '---' line; only the text after the first one is
    # copied. -Whole copies the entire file. Piped text is always copied whole: it is already the message.
    # Default must be 'Text': with 'Path' the binder locks to that set and rejects piped strings.
    [CmdletBinding(DefaultParameterSetName = 'Text')]
    param (
        [Parameter(Mandatory, Position = 0, ParameterSetName = 'Path', ValueFromPipelineByPropertyName)]
        [Alias('FullName')]
        [string]$Path,

        [Parameter(Mandatory, ParameterSetName = 'Text', ValueFromPipeline)]
        [AllowEmptyString()]
        [string[]]$Markdown,

        [Parameter(ParameterSetName = 'Path')]
        [switch]$Whole
    )

    begin { $lines = [System.Collections.Generic.List[string]]::new() }
    process {
        if ($PSCmdlet.ParameterSetName -eq 'Text') { $lines.AddRange($Markdown); return }
        $md = Get-Content -LiteralPath $Path -Raw
        if (-not $Whole) { $md = ($md -split '(?m)^---\s*$', 2)[-1] }
        ConvertTo-PasteHtml $md | Set-ClipboardHtml -PlainText $md.Trim()
    }
    end {
        if ($PSCmdlet.ParameterSetName -ne 'Text') { return }
        # Text copied from a terminal may hold box-drawn tables; turn them back into Markdown tables.
        $md = ConvertFrom-BoxTable ($lines -join "`n")
        ConvertTo-PasteHtml $md | Set-ClipboardHtml -PlainText $md.Trim()
    }
}

function Copy-AsList {
    # Copies objects as a plain-text list for proportional-font text boxes (SysAid descriptions, chat),
    # where Format-Table's space-padded columns don't line up. One line per object, values joined by
    # -Separator; -Block puts each property on its own "name: value" line instead, for wide objects.
    # Example: Get-ADUser ... | Select name, mail | Copy-AsList
    param (
        [Parameter(Mandatory, ValueFromPipeline)]
        [object]$InputObject,

        [string]$Separator = ' – ',
        [string]$Bullet = '',
        [switch]$Block
    )

    begin { $out = [System.Collections.Generic.List[string]]::new() }
    process {
        $props = $InputObject.PSObject.Properties | Where-Object MemberType -match 'Property'
        if ($InputObject -is [string] -or $InputObject -is [ValueType]) {
            $out.Add("$Bullet$InputObject")
        } elseif ($Block) {
            $out.Add((($props | ForEach-Object { "$($_.Name): $($_.Value)" }) -join "`r`n") + "`r`n")
        } else {
            $out.Add($Bullet + (($props | ForEach-Object { $_.Value }) -join $Separator))
        }
    }
    end {
        $text = ($out -join "`r`n").TrimEnd()
        Set-Clipboard -Value $text
        $text
    }
}


# Generated dotfiles
# ----------------------------------------------------------

# Regenerate ~/.gitconfig (see the dotfiles README) when git/gitconfig or ~/.gitconfig.local is newer, so an edit
# or a git pull takes effect without a manual rerun. Comparing dates takes milliseconds; Python runs only after a
# change. This file is linked to, or dot-sourced by a stub (Windows), from the dotfiles repository, so its own path
# locates the repository.
& {
    $self = Get-Item -LiteralPath $PSCommandPath
    $real = if ($self.LinkTarget) { $self.ResolveLinkTarget($true) } else { $self }
    $repo = Split-Path (Split-Path $real.FullName)
    $dest = Get-Item -LiteralPath (Join-Path $HOME '.gitconfig') -ErrorAction Ignore
    $stale = foreach ($src in (Join-Path $repo 'git/gitconfig'), (Join-Path $HOME '.gitconfig.local')) {
        $s = Get-Item -LiteralPath $src -ErrorAction Ignore
        if ($s -and (-not $dest -or $s.LastWriteTimeUtc -gt $dest.LastWriteTimeUtc)) { $s }
    }
    if ($stale -and (Get-Command python -ErrorAction SilentlyContinue)) {
        python (Join-Path $repo 'link_maker.py') --generated-only --quiet
    }
}

# Aliases
# ----------------------------------------------------------

Set-Alias nl Add-LineNumber

# User prompt
# ----------------------------------------------------------

$esc    = [char]27
$reset  = "$esc[0m"
$bold   = "$esc[1m"
$red    = "$esc[31m"
$green  = "$esc[32m"
$yellow = "$esc[33m"
$cyan   = "$esc[36m"
$gray   = "$esc[90m"
$white  = "$esc[97m"

function prompt {
    $lastOk = $?  # must be first — any other expression resets it
    $savedExitCode = $global:LASTEXITCODE

    try {

        $p     = $ExecutionContext.SessionState.Path.CurrentLocation
        $short = $p -replace [regex]::Escape($HOME), '~'

        $isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
            [Security.Principal.WindowsBuiltInRole]::Administrator
        )
        $adminPart = if ($isAdmin) { "${red}${bold}[ADMIN]${reset} " } else { '' }

        $gitPart = ''
        git rev-parse --git-dir 2>$null | Out-Null
        if ($LASTEXITCODE -eq 0) {
            $branch = git symbolic-ref --short HEAD 2>$null
            if ($LASTEXITCODE -ne 0) {
                $branch = git rev-parse --short HEAD 2>$null
            }
            $dirty = git status --porcelain 2>$null
            if ($dirty) {
                $gitPart = " (${yellow}${branch}*${reset})"
            } else {
                $gitPart = " (${green}${branch}${reset})"
            }
        }

        $venvPart = ''
        if ($env:VIRTUAL_ENV) {
            $venvPart = " ${gray}[$(Split-Path $env:VIRTUAL_ENV -Leaf)]${reset}"
        }

        $arrow = if ($lastOk) { "${white}>${reset}" } else { "${red}>${reset}" }

        "$adminPart${gray}PS${reset} ${cyan}${short}${reset}$gitPart$venvPart $arrow "
    } finally {
        $global:LASTEXITCODE = $savedExitCode
    }
}

