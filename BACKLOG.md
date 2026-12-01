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
  `DotfilesHealthCheck` has a second check in `health-check.log` (first one ran by hand on 2026-12-01).
  Gate: on or after 2026-12-08.
- **Confirm the first scheduled WSL compaction.** `WslCompact` last compacted on 2026-12-01, so the next is due on
  or after 2026-12-31. Next: `wsl-compact.log` has a `compacted` line, not `FAILED` or a run of `skipped`.
  Gate: on or after 2027-01-02.
- **Test `windows/apply.ps1` and `arch/apply.sh` on a fresh install.** Both ran only on this machine, where
  everything was already in place; the `search`, `wsl` and `debloat` modules were not re-run on 2026-12-01, and the
  `wsl` module's NAT step has only run where the network was already set.
  Gate: the next fresh Windows or Arch setup (or a throwaway VM).
- **Revisit sparse VHDs when WSL drops "experimental".** On WSL 3.0.5, `--set-sparse` is still experimental, with
  open reports of host-space leaks ([#42179](https://github.com/microsoft/WSL/issues/42179)) and corruption when
  the host disk fills ([#41837](https://github.com/microsoft/WSL/issues/41837)). If both are fixed, sparse plus the
  weekly `fstrim` could replace `WslCompact`. Also watch [#42381](https://github.com/microsoft/WSL/issues/42381)
  (ext4 stall on 3.0.5); the 2.7.14 installer stays on the WSL releases page for a rollback. Gate: a WSL release.
- **Move games to a second SSD.** Games use about 195 GB of the 475 GB C: drive. The ANV15-51 has a free M.2 2280
  slot (PCIe Gen 3); 2 TB is safe, 4 TB is reported to work. Steam (Settings → Storage) and Battle.net can move
  installed games without re-downloading. Gate: the user buys a drive.
- **Decide on leftovers.** The 1.2 GB of upstream clones in WSL
  `~/moodle-vpl-staging` (the setup is saved in `Pedro-V/moodle-vpl-staging`); the unmerged `feat/uploader-env-vars`
  branch of `comp0197` (main is 55 commits ahead); the stray Vim swap file `editor/vim/aux/.swp` in the WSL clone
  (2026-06-24, no file name). Gate: the user decides.
- **Remove the GUI links in Arch.** `link_maker.py` now skips desktop-only entries in WSL, but the Arch clone still
  has `~/.config/i3` and `~/.config/Code/User/{settings,keybindings,chatLanguageModels}.json` links from earlier runs.
  Next: once the Arch clone has pulled the change, delete those links and confirm `python3 link_maker.py --dry-run`
  shows them as `[skip]`. Gate: the change is pushed.
