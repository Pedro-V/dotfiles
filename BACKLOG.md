# Backlog

- **Run `link_maker.py` once on each other machine.** After pulling, `python link_maker.py` writes the
  Windows profile stub into the real Documents folder and links VS Code's files one by one; a `~/.gitconfig`
  that links to `git/gitconfig` switches to the generated file by itself at shell start. An include-based
  `~/.gitconfig` still needs its own lines (paths, `safe.directory`, `sshCommand`) moved into
  `~/.gitconfig.local` first; compare `git config --global --includes --list` before and after. The Windows PC and
  its WSL Arch clone are done. Gate: the next session on another machine.
- **Delete the 2026-12-01 link backups** once the linked files have worked for a week:
  `OneDrive\Documentos\PowerShell\Microsoft.PowerShell_profile.ps1.bak-20261201-025012` (the September profile)
  and, in `%APPDATA%\Code\User`, `settings.json.bak-20261201-025012` and
  `chatLanguageModels.json.bak-20261201-025012`. Gate: on or after 2026-12-08.
- **Delete the `~/.gitconfig` backup** `~/.gitconfig.bak-20261129-072119` (the include-based file replaced by the
  generated one) once git has worked normally for a week. Gate: on or after 2026-12-06.
- **Watch WhatsApp Web at its 2 GB cap.** Unknown how it behaves when writes hit the quota. Next: check that its
  storage stays at or under 2 GB and media still loads; if media fails, raise `fixedLimit` in
  `windows/firefox-user.js` or drop the cap. Gate: on or after 2027-01-05, or when its storage nears 2 GB.
- **Confirm the first weekly maintenance runs.** Next: in Arch, `journalctl -u fstrim -u paccache -u docker-image-prune
  --since 2026-12-07` shows one successful run each; `%LOCALAPPDATA%\dotfiles\logs\nvidia-cache-clean.log` has a
  2026-12-06 line; Settings → System → Storage → Storage Sense shows "Every week" (set through the registry only).
  `DotfilesHealthCheck` has a second check in `health-check.log` (first one ran by hand on 2026-12-01), its first
  with the WSL NAT and stale-VM checks: an `ok` line, or findings with no `wsl nat:`, `vm:` or `FAILED` line.
  Gate: on or after 2026-12-08.
- **Confirm the first scheduled WSL compaction.** `WslCompact` last compacted on 2026-12-01, so the next is due on
  or after 2026-12-31. Next: `wsl-compact.log` has a `compacted` line, not `FAILED` or a run of `skipped`.
  Gate: on or after 2027-01-02.
- **Test `windows/apply.ps1` and `arch/apply.sh` on a fresh install.** Both ran only on this machine, where
  everything was already in place; the `search`, `wsl` and `debloat` modules were not re-run on 2026-12-01, and the
  `wsl` module's NAT step has only run where the network was already set, and not since its `hnsdiag` parsing moved
  into `Select-StaleWslNetwork` (covered by Pester tests on real `hnsdiag` output).
  Gate: the next fresh Windows or Arch setup (or a throwaway VM).
- **Revisit sparse VHDs when WSL drops "experimental".** On WSL 3.0.5, `--set-sparse` is still experimental, with
  open reports of host-space leaks ([#42179](https://github.com/microsoft/WSL/issues/42179)) and corruption when
  the host disk fills ([#41837](https://github.com/microsoft/WSL/issues/41837)). If both are fixed, sparse plus the
  weekly `fstrim` could replace `WslCompact`. Also watch [#42381](https://github.com/microsoft/WSL/issues/42381)
  (ext4 stall on 3.0.5); the 2.7.14 installer stays on the WSL releases page for a rollback. Gate: a WSL release.
- **Move games to a second SSD.** Games use about 195 GB of the 475 GB C: drive. The ANV15-51 has a free M.2 2280
  slot (PCIe Gen 3); 2 TB is safe, 4 TB is reported to work. Steam (Settings → Storage) and Battle.net can move
  installed games without re-downloading. Until then, uninstalling unplayed games frees the most space; the largest
  on 2026-12-01 were World of Warcraft (52 GB), LEGO Batman: Legacy of the Dark Knight (45 GB), Dispatch (23 GB)
  and Heroes of the Storm (15.5 GB). Gate: the user buys a drive, or picks games to remove.
- **Account for the rest of "Installed apps".** Settings → Storage showed 278 GB on 2026-12-01; a folder scan placed
  about 243 GB (games, WSL disk, Program Files, AppData, ProgramData). `C:\Program Files\WindowsApps` was not
  measured because it needs admin rights. Next: read its size with local elevation; if that leaves a large gap,
  compare against Settings → Apps → Installed apps sorted by size. Gate: none.
- **Share one `Write-Log` across the scheduled scripts.** `health-check.ps1`, `nvidia-cache-clean.ps1` and
  `wsl-compact.ps1` each define their own; only `wsl-compact.ps1`'s keeps an entry on one stamped line (line breaks
  to spaces, NULs and control characters dropped), which `Get-LogFindings` relies on. Next: move it to a
  dot-sourced `windows/log.ps1` (ASCII-only for Windows PowerShell 5.1), point the three scripts at it, and move its
  tests from `tests/WslCompact.Tests.ps1`. Gate: none.
- **Rebuild `moodle-src` before using the VPL staging setup again.** WSL `~/moodle-vpl-staging/moodle-src/moodle`
  (the Moodle tree bind-mounted at `/var/www/html`) was deleted on 2026-12-01, with its untracked `config.php` and
  plugin copies; the Postgres and moodledata Docker volumes remain. Next: clone `moodle/moodle` at the release recorded
  in the database (`mdl_config.release`), copy `plugin-src-vpl` to `mod/vpl` and `plugin-src-qtype` to
  `question/type/vplquestion`, recreate `config.php` from the `db` service in `docker-compose.yml` (mode 644), and
  remove the root-owned `vplharness_src` leftovers there (`sudo`; identical to the tracked copies). Then add these
  steps to that repo's `NOTES.md`. Gate: the staging setup is needed.
- **Check a real paste of `Copy-MarkdownAsHtml` in Teams and Outlook.** `2a700b0` puts an empty paragraph
  (`<p>&nbsp;</p>`) between blocks and escapes raw HTML; only the HTML output was tested (Pester). *Inference*:
  Teams keeps the empty paragraph, and Outlook may show a double gap because it also adds `<p>` margins. Next: paste
  a message with paragraphs, a list and `<data>` into each. If Outlook doubles the gap, add a `-Target Teams|Outlook`
  parameter that leaves out the empty paragraph for Outlook. Gate: the next message pasted with it.
