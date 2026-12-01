#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.5.0' }

# Tests for the clipboard helpers of shell/Microsoft.PowerShell_profile.ps1:
# Expand-WrappedText, ConvertFrom-BoxTable, ConvertTo-PasteHtml, Set-ClipboardHtml (mocked) and Copy-MarkdownAsHtml.
# Only these function definitions are loaded; the rest of the profile is not executed.

BeforeAll {
    $profilePath = Join-Path $PSScriptRoot '..\shell\Microsoft.PowerShell_profile.ps1'
    $tokens = $null; $errors = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseFile(
        (Resolve-Path $profilePath).Path, [ref]$tokens, [ref]$errors)
    $topLevel = $ast.EndBlock.Statements |
        Where-Object { $_ -is [System.Management.Automation.Language.FunctionDefinitionAst] }

    foreach ($name in 'Expand-WrappedText', 'ConvertFrom-BoxTable', 'ConvertTo-PasteHtml', 'Set-ClipboardHtml', 'Copy-MarkdownAsHtml') {
        $def = $topLevel | Where-Object Name -eq $name | Select-Object -First 1
        if (-not $def) { throw "Function '$name' not found at top level of $profilePath" }
        . ([scriptblock]::Create($def.Extent.Text))
    }
}

Describe 'ConvertFrom-BoxTable' {
    It 'converts a simple box table into a Markdown pipe table' {
        $text = @'
┌──────┬───────┐
│ Nome │ Valor │
├──────┼───────┤
│ a    │ 1     │
├──────┼───────┤
│ b    │ 2     │
└──────┴───────┘
'@
        ConvertFrom-BoxTable -Text $text | Should -Be (@(
                '| Nome | Valor |'
                '| --- | --- |'
                '| a | 1 |'
                '| b | 2 |') -join "`n")
    }

    It 'joins a cell wrapped over several lines with spaces' {
        $text = @'
┌──────┬──────────────┐
│ Item │ Descrição    │
├──────┼──────────────┤
│ x    │ primeira     │
│      │ segunda      │
│      │ terceira     │
├──────┼──────────────┤
│ y    │ única        │
└──────┴──────────────┘
'@
        $result = (ConvertFrom-BoxTable -Text $text) -split "`n"
        $result | Should -HaveCount 4
        $result[2] | Should -Be '| x | primeira segunda terceira |'
        $result[3] | Should -Be '| y | única |'
    }

    It 'escapes a pipe inside a cell' {
        $text = @'
┌───────┬─────────┐
│ Cmd   │ Efeito  │
├───────┼─────────┤
│ a | b │ x | y   │
├───────┼─────────┤
│ c     │ d       │
└───────┴─────────┘
'@
        $result = (ConvertFrom-BoxTable -Text $text) -split "`n"
        $result[2] | Should -Be '| a \| b | x \| y |'
    }

    It 'keeps accented text intact' {
        $text = @'
┌───────┬──────┐
│ Ação  │ Café │
├───────┼──────┤
│ ação  │ café │
├───────┼──────┤
│ pão   │ chá  │
└───────┴──────┘
'@
        $result = (ConvertFrom-BoxTable -Text $text) -split "`n"
        $result[0] | Should -Be '| Ação | Café |'
        $result[2] | Should -Be '| ação | café |'
    }

    It 'passes text before and after the table through unchanged' {
        $text = "Antes da tabela`n┌───┬───┐`n│ A │ B │`n├───┼───┤`n│ 1 │ 2 │`n├───┼───┤`n│ 3 │ 4 │`n└───┴───┘`nDepois da tabela"
        ConvertFrom-BoxTable -Text $text | Should -Be (@(
                'Antes da tabela'
                '| A | B |'
                '| --- | --- |'
                '| 1 | 2 |'
                '| 3 | 4 |'
                'Depois da tabela') -join "`n")
    }

    It 'keeps the rows read so far when the copy is cut off before the bottom border' {
        $text = "┌───┬───┐`n│ A │ B │`n├───┼───┤`n│ 1 │ 2 │`n├───┼───┤`n│ 3 │ 4 │"
        ConvertFrom-BoxTable -Text $text | Should -Be (@(
                '| A | B |'
                '| --- | --- |'
                '| 1 | 2 |'
                '| 3 | 4 |') -join "`n")
    }

    It 'converts rounded-corner tables' {
        $text = "╭───┬───╮`n│ A │ B │`n├───┼───┤`n│ 1 │ 2 │`n├───┼───┤`n│ 3 │ 4 │`n╰───┴───╯"
        ConvertFrom-BoxTable -Text $text | Should -Be (@(
                '| A | B |'
                '| --- | --- |'
                '| 1 | 2 |'
                '| 3 | 4 |') -join "`n")
    }

    It 'converts two tables in one text and keeps the text between them' {
        $text = "┌───┬───┐`n│ A │ B │`n├───┼───┤`n│ 1 │ 2 │`n├───┼───┤`n│ 1b│ 2b│`n└───┴───┘`nEntre`n╭───┬───┬───╮`n│ C │ D │ E │`n├───┼───┼───┤`n│ 3 │ 4 │ 5 │`n├───┼───┼───┤`n│ 6 │ 7 │ 8 │`n╰───┴───┴───╯"
        ConvertFrom-BoxTable -Text $text | Should -Be (@(
                '| A | B |'
                '| --- | --- |'
                '| 1 | 2 |'
                '| 1b | 2b |'
                'Entre'
                '| C | D | E |'
                '| --- | --- | --- |'
                '| 3 | 4 | 5 |'
                '| 6 | 7 | 8 |') -join "`n")
    }

    It 'handles CRLF line endings' {
        $text = "┌───┬───┐`r`n│ A │ B │`r`n├───┼───┤`r`n│ 1 │ 2 │`r`n├───┼───┤`r`n│ 3 │ 4 │`r`n└───┴───┘"
        ConvertFrom-BoxTable -Text $text | Should -Be "| A | B |`n| --- | --- |`n| 1 | 2 |`n| 3 | 4 |"
    }

    It 'converts a table with a single data row' {
        $text = "┌───┬───┐`n│ A │ B │`n├───┼───┤`n│ 1 │ 2 │`n└───┴───┘"
        ConvertFrom-BoxTable -Text $text | Should -Be "| A | B |`n| --- | --- |`n| 1 | 2 |"
    }

    Context 'negative controls' {
        It 'returns plain text with no table unchanged' {
            $text = "Primeira linha`n`nSegunda linha com ação`n- item"
            ConvertFrom-BoxTable -Text $text | Should -Be $text
        }

        It 'does not turn a line with │ outside a table border into a table' {
            $text = "Antes`n│ A │ B │`nDepois"
            ConvertFrom-BoxTable -Text $text | Should -Be $text
        }

        It 'does not emit a table for text containing only an unrelated pipe character' {
            $text = 'a | b | c'
            ConvertFrom-BoxTable -Text $text | Should -Be $text
        }
    }
}

Describe 'Expand-WrappedText' {
    It 'joins a hard-wrapped paragraph into one line' {
        $text = "Esta frase foi quebrada`nem três linhas`ndo terminal."
        Expand-WrappedText -Text $text | Should -Be 'Esta frase foi quebrada em três linhas do terminal.'
    }

    It 'keeps a blank line as a paragraph break' {
        $text = "Parágrafo um`ncontinua aqui.`n`nParágrafo dois`ncontinua também."
        Expand-WrappedText -Text $text | Should -Be "Parágrafo um continua aqui.`n`nParágrafo dois continua também."
    }

    It 'does not merge numbered items into the previous line' {
        $text = "Passos:`n1. primeiro`n2. segundo`ncontinuação do segundo"
        Expand-WrappedText -Text $text | Should -Be "Passos:`n1. primeiro`n2. segundo continuação do segundo"
    }

    It 'does not merge bulleted items (-, *, •) into the previous line' {
        $text = "Lista:`n- um`n* dois`n• três`nquebra do três"
        Expand-WrappedText -Text $text | Should -Be "Lista:`n- um`n* dois`n• três quebra do três"
    }

    It 'handles CRLF input and returns LF' {
        $text = "linha um`r`nlinha dois`r`nlinha três`r`n1. item`r`n- outro"
        Expand-WrappedText -Text $text | Should -Be "linha um linha dois linha três`n1. item`n- outro"
    }

    It 'keeps a blank line as a paragraph break in CRLF input and returns LF' {
        $text = "linha um`r`nlinha dois`r`n`r`nnovo parágrafo"
        Expand-WrappedText -Text $text | Should -Be "linha um linha dois`n`nnovo parágrafo"
    }

    It 'collects piped strings, one per line, and joins them as one text' {
        $result = 'café com', 'leite', '', 'outro parágrafo' | Expand-WrappedText
        $result | Should -Be "café com leite`n`noutro parágrafo"
    }

    It 'reads a file with -Path' {
        $file = Join-Path $TestDrive 'wrapped.txt'
        [System.IO.File]::WriteAllText($file, "ação quebrada`nem duas linhas`n`n- item`n", [System.Text.UTF8Encoding]::new($false))
        Expand-WrappedText -Path $file | Should -Be "ação quebrada em duas linhas`n`n- item"
    }

    It 'reads piped file objects' {
        $file = Join-Path $TestDrive 'piped.txt'
        [System.IO.File]::WriteAllText($file, "a`nb", [System.Text.UTF8Encoding]::new($false))
        Get-Item $file | Expand-WrappedText | Should -Be 'a b'
    }

    It 'returns text without line breaks unchanged' {
        Expand-WrappedText -Text 'uma linha só' | Should -Be 'uma linha só'
    }

    It 'returns nothing for empty piped input' {
        @() | Expand-WrappedText | Should -BeNullOrEmpty
    }
}

Describe 'ConvertTo-PasteHtml' {
    It 'keeps a placeholder in angle brackets as visible text' {
        ConvertTo-PasteHtml 'A partir de <data>, ok.' | Should -Match '&lt;data&gt;'
    }

    It 'puts an empty paragraph between top-level blocks' {
        $html = ConvertTo-PasteHtml "Um.`n`nDois.`n`n- a`n- b`n`nTrês."
        ([regex]::Matches($html, '<p>&nbsp;</p>')).Count | Should -Be 3
    }

    It 'adds no empty paragraph inside a list' {
        ConvertTo-PasteHtml "- a`n`n- b" | Should -Not -Match '&nbsp;'
    }
}

Describe 'Copy-MarkdownAsHtml' {
    BeforeEach {
        $script:copied = $null
        Mock Set-ClipboardHtml { $script:copied = @{ Html = ($Html -join "`n"); PlainText = $PlainText } }
    }

    It 'copies a piped box table as an HTML table' {
        $text = "┌───────┬──────┐", "│ Ação  │ Café │", "├───────┼──────┤", "│ ação  │ café │", "├───────┼──────┤", "│ pão   │ chá  │", "└───────┴──────┘"
        $text | Copy-MarkdownAsHtml
        Should -Invoke Set-ClipboardHtml -Times 1 -Exactly
        $copied.Html | Should -Match '<table>'
        $copied.Html | Should -Match '<th>Ação</th>'
        $copied.Html | Should -Match '<td>café</td>'
        $copied.PlainText | Should -Be "| Ação | Café |`n| --- | --- |`n| ação | café |`n| pão | chá |"
    }

    It 'passes plain Markdown text through and trims the plain-text version' {
        "# Título", "", "Texto com **negrito**.", "" | Copy-MarkdownAsHtml
        $copied.Html | Should -Match '<h1[^>]*>Título</h1>'
        $copied.Html | Should -Match '<strong>negrito</strong>'
        $copied.PlainText | Should -Be "# Título`n`nTexto com **negrito**."
    }

    It 'does not produce a table for a line with │ outside a table border' {
        "Texto │ solto" | Copy-MarkdownAsHtml
        $copied.Html | Should -Not -Match '<table'
        $copied.PlainText | Should -Be 'Texto │ solto'
    }

    It 'copies only the part after the first --- line from -Path' {
        $file = Join-Path $TestDrive 'draft.md'
        [System.IO.File]::WriteAllText($file, "Nota para o agente`n---`nMensagem final`n---`nresto`n", [System.Text.UTF8Encoding]::new($false))
        Copy-MarkdownAsHtml -Path $file
        $copied.PlainText | Should -Not -Match 'Nota para o agente'
        $copied.PlainText | Should -Match '^Mensagem final'
        $copied.PlainText | Should -Match 'resto'
        $copied.Html | Should -Not -Match 'Nota para o agente'
    }

    It 'copies the whole file with -Whole' {
        $file = Join-Path $TestDrive 'whole.md'
        [System.IO.File]::WriteAllText($file, "Nota para o agente`n---`nMensagem final`n", [System.Text.UTF8Encoding]::new($false))
        Copy-MarkdownAsHtml -Path $file -Whole
        $copied.PlainText | Should -Match 'Nota para o agente'
        $copied.PlainText | Should -Match 'Mensagem final'
    }

    It 'copies a file without a --- line entirely' {
        $file = Join-Path $TestDrive 'nosplit.md'
        [System.IO.File]::WriteAllText($file, "Só uma mensagem`n", [System.Text.UTF8Encoding]::new($false))
        Copy-MarkdownAsHtml -Path $file
        $copied.PlainText | Should -Be 'Só uma mensagem'
    }

    It 'accepts piped file objects' {
        $file = Join-Path $TestDrive 'piped.md'
        [System.IO.File]::WriteAllText($file, "Nota`n---`nCorpo`n", [System.Text.UTF8Encoding]::new($false))
        Get-Item $file | Copy-MarkdownAsHtml
        $copied.PlainText | Should -Be 'Corpo'
    }
}
