# Backlog

- **Push the local commits.** The commits after `5716451` (profile synced with the live copy and `Copy-AsList`,
  `link_maker.py` fixes, this backlog, box-table support in `Copy-MarkdownAsHtml`, the generated `~/.gitconfig`)
  are local only. Gate: the user
  approves the push.
- **Add Pester tests for the profile's clipboard helpers.** `ConvertFrom-BoxTable`, `Expand-WrappedText` and the
  Markdown step of `Copy-MarkdownAsHtml` have no tests. They were checked only by hand. Cover wrapped cells, a `|`
  inside a cell, accents, text around the table and a copy that cuts the table off. Put the functions under test in a
  module or dot-source the profile. Gate: none.
- **Add `.gitattributes`.** Git warns "CRLF will be replaced by LF" on the profile and `settings.json`. With no
  attributes file, line endings depend on each machine's `core.autocrlf` setting. Set `* text=auto` and
  `*.ps1 text eol=crlf`, then renormalize (`git add --renormalize .`). Gate: none. Check that the linked live files
  still load afterwards.
- **Catch link drift automatically.** The profile had silently become a plain copy. Add a weekly scheduled task
  that runs `python link_maker.py --dry-run --color never` and shows a desktop notification when any line starts
  with `[would]` or `[fail]` (`[fail]` also covers a generated `~/.gitconfig` changed by `git config --global`).
  Gate: the user approves the scheduled task.
- **Delete the `~/.gitconfig` backup** `~/.gitconfig.bak-20261129-072119` (the include-based file replaced by the
  generated one) once git has worked normally for a week. Gate: on or after 2026-12-06.
