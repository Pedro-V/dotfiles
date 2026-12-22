# Backlog

- **Turn on Secure Boot on this PC.** It reads off (`UEFISecureBootEnabled` is 0 on 2026-12-22) while BitLocker protects
  C:, and the weekly health check reports it. Next: have the BitLocker recovery key at hand and suspend BitLocker for
  one restart (`manage-bde -protectors -disable C: -RebootCount 1`, elevated), since the change can make Windows ask for
  the key; then turn it on in the UEFI settings. If it is off on purpose, drop that part of
  `windows/checks/encryption.ps1`. Gate: the user restarts into the UEFI settings.
- **Confirm the first unattended runs of the changed jobs.** `NvidiaCacheClean` was refused on 2026-12-20 because the
  laptop was on battery; its new settings have only had a manual start. `man-db.service` runs only on AC power and has
  not run since its timer was changed. Next: the task ran on or after 2026-12-27 with result 0, and
  `journalctl -u man-db` in Arch shows a finished run. Gate: on or after 2027-01-05.
- **Install NVIDIA driver 621.47.** It has been downloaded since 2026-12-06 (3.92 GB) and the cleanup keeps it because
  621.40 is still installed. Installing it frees that space at the next weekly run. Gate: the user installs it.
- **Run `link_maker.py` once on each other machine.** After pulling, `python link_maker.py` writes the Windows profile
  stub into the real Documents folder and links VS Code's files one by one; a `~/.gitconfig` that links to
  `git/gitconfig` switches to the generated file by itself at shell start. An include-based `~/.gitconfig` still needs
  its own lines (paths, `safe.directory`, `sshCommand`) moved into `~/.gitconfig.local` first; compare `git config
  --global --includes --list` before and after. Since `7533b4c` the shared file has no e-mail, so every clone there
  refuses to commit until it has one: on a personal machine, set `[user] email` in `~/.gitconfig.local`; on a work
  machine, set it per clone. The Windows PC and its WSL Arch clone are done. Install gitleaks there too, or commits go
  unscanned with a warning (README). Gate: the next session on another machine.
- **Watch WhatsApp Web at its 2 GB cap.** Unknown how it behaves when writes hit the quota. Next: check that its
  storage stays at or under 2 GB and media still loads; if media fails, raise `fixedLimit` in
  `windows/firefox-user.js` or drop the cap. Gate: on or after 2027-01-05, or when its storage nears 2 GB.
- **Confirm the first scheduled WSL compaction.** `WslCompact` last compacted on 2026-12-01, so the next is due on
  or after 2026-12-31. Next: `wsl-compact.log` has a `compacted` line, not `FAILED` or a run of `skipped`.
  Gate: on or after 2027-01-02.
- **Test `windows/apply.ps1` on a fresh install.** It ran only on this machine, where everything was already in place;
  the `search`, `wsl` and `debloat` modules were not re-run on 2026-12-01, and the `wsl` module's NAT step has only run
  where the network was already set, and not since its `hnsdiag` parsing moved into `Select-StaleWslNetwork` (covered by
  Pester tests on real `hnsdiag` output). The script now ends with exit code 1 and a list of errors when a module fails,
  so check that `hnsdiag.exe list networks` exits 0 when it succeeds. `arch/apply.sh` passed on a fresh WSL distro on
  2026-12-21. Gate: the next fresh Windows setup (or a throwaway VM).
- **Revisit sparse VHDs when WSL drops "experimental".** On WSL 3.0.5, `--set-sparse` is still experimental, with
  open reports of host-space leaks ([#42179](https://github.com/microsoft/WSL/issues/42179)) and corruption when
  the host disk fills ([#41837](https://github.com/microsoft/WSL/issues/41837)). If both are fixed, sparse plus the
  weekly `fstrim` could replace `WslCompact`. Also watch [#42381](https://github.com/microsoft/WSL/issues/42381)
  (ext4 stall on 3.0.5); the 2.7.14 installer stays on the WSL releases page for a rollback. Both sparse issues were
  still open on 2026-12-21, and the 3.1.0 pre-release notes list no sparse fix. Gate: the next stable WSL release.
- **Check a real paste of `Copy-MarkdownAsHtml` in Teams and Outlook.** `2a700b0` puts an empty paragraph
  (`<p>&nbsp;</p>`) between blocks and escapes raw HTML; only the HTML output was tested (Pester). *Inference*:
  Teams keeps the empty paragraph, and Outlook may show a double gap because it also adds `<p>` margins. Next: paste
  a message with paragraphs, a list and `<data>` into each. If Outlook doubles the gap, add a `-Target Teams|Outlook`
  parameter that leaves out the empty paragraph for Outlook. Outlook on the web froze when driven through Claude in
  Chrome on 2026-12-21, so check it by hand. Gate: the next message pasted with it.
