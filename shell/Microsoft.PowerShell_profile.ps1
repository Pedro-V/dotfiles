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
        $pattern = '(?<!\r?\n)\r?\n(?!\r?\n|\d+\.|\s*[-*•])\s*'
        $lines = [System.Collections.Generic.List[string]]::new()
    }

    process {
        if ($PSCmdlet.ParameterSetName -eq 'Path') {
            ([string](Get-Content -LiteralPath $Path -Raw) -replace $pattern, ' ').TrimEnd()
        } else {
            $lines.AddRange($Text)
        }
    }

    end {
        if ($lines.Count) { (($lines -join "`n") -replace $pattern, ' ').TrimEnd() }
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
        ($md | ConvertFrom-Markdown).Html | Set-ClipboardHtml -PlainText $md.Trim()
    }
    end {
        if ($PSCmdlet.ParameterSetName -ne 'Text') { return }
        $md = $lines -join "`n"
        ($md | ConvertFrom-Markdown).Html | Set-ClipboardHtml -PlainText $md.Trim()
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

