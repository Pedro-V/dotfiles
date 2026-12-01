# Backlog

- **Run `link_maker.py` once on each other machine.** After pulling, `python link_maker.py` writes the
  Windows profile stub into the real Documents folder and links VS Code's files one by one; a `~/.gitconfig`
  that links to `git/gitconfig` switches to the generated file by itself at shell start. An include-based
  `~/.gitconfig` still needs its own lines (paths, `safe.directory`, `sshCommand`) moved into
  `~/.gitconfig.local` first; compare `git config --global --includes --list` before and after. This includes
  the WSL Arch clone (`.bashrc`, `.bash_profile`). Gate: the next session on that machine.
- **Make the Windows profile stub portable across PCs.** The stub holds the absolute path
  `C:\Users\minga\repos\dotfiles\...` and lives in OneDrive, which syncs it to every Windows PC on the account. A PC
  whose clone is elsewhere would rewrite it, and the two PCs would fight over it through OneDrive. Next: when the
  repository is under the home folder, have `link_maker.py` write `. (Join-Path $HOME 'repos\dotfiles\shell\...')`,
  add a test, and regenerate. Gate: none; do it before a second Windows PC runs `link_maker.py`.
- **Run the tests in CI.** `python -m unittest test_link_maker` and `Invoke-Pester tests` run only by hand. Next: a
  GitHub Actions workflow running both on `windows-latest`, plus the unittest on `ubuntu-latest`, on every push.
  Gate: none.
- **Check link drift in the WSL clone too.** `DotfilesHealthCheck` runs `link_maker.py --dry-run` only for the
  Windows clone. Next: when the distro is already running, also run it inside Arch
  (`wsl.exe -d archlinux -- python3 <clone>/link_maker.py --dry-run --color never`) and report `[would]`/`[fail]`
  lines. Gate: none.
- **Confirm the health check's Arch branch.** Every run so far found Arch not running, so
  `systemctl --failed` was never read. Next: run `windows\health-check.ps1 -Force -NoNotify` while Arch is running
  and confirm an `arch:` line other than `skipped`, or none with `ok`. Gate: the next session with Arch running.
- **Delete the 2026-12-01 link backups** once the linked files have worked for a week:
  `OneDrive\Documentos\PowerShell\Microsoft.PowerShell_profile.ps1.bak-20261201-025012` (the September profile)
  and, in `%APPDATA%\Code\User`, `settings.json.bak-20261201-025012` and
  `chatLanguageModels.json.bak-20261201-025012`. Gate: on or after 2026-12-08.
- **Check the `bashrc` startup check on Linux.** It passed only `bash -n` (2026-11-29). Next: touch
  `~/.gitconfig.local`, open a shell, and confirm `~/.gitconfig` is regenerated once and the next shell runs no
  Python. Gate: the next Linux session.
- **Delete the `~/.gitconfig` backup** `~/.gitconfig.bak-20261129-072119` (the include-based file replaced by the
  generated one) once git has worked normally for a week. Gate: on or after 2026-12-06.
- **Verify the WhatsApp Web storage fix in Firefox.** Its site data was cleared on 2026-12-01 and `user.js` caps
  best-effort storage at 10 GB (2 GB per site). Next: after signing in again, confirm `permissions.sqlite` holds
  `persistent-storage` = 2 (block) for `https://web.whatsapp.com`, and that byte 8 of
  `storage/default/https+++web.whatsapp.com/.metadata-v2` is 0 (not persisted). Gate: the user has signed in.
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
  everything was already in place; the `search`, `wsl` and `debloat` modules were not re-run on 2026-12-01.
  Gate: the next fresh Windows or Arch setup (or a throwaway VM).
- **Silence WSL's NAT overlap warning.** WSL 3.0.5 warns on every start that its saved NAT range
  (`172.17.144.0/20`) overlaps Docker's default. Docker now uses `10.200.0.0/24` (`arch/root/etc/docker/daemon.json`),
  so it is cosmetic. Next: reset WSL's saved NAT network so it picks a range outside `172.17.0.0/16`.
  Gate: the user approves (needs elevation); low priority.
- **Revisit sparse VHDs when WSL drops "experimental".** On WSL 3.0.5, `--set-sparse` is still experimental, with
  open reports of host-space leaks ([#42179](https://github.com/microsoft/WSL/issues/42179)) and corruption when
  the host disk fills ([#41837](https://github.com/microsoft/WSL/issues/41837)). If both are fixed, sparse plus the
  weekly `fstrim` could replace `WslCompact`. Also watch [#42381](https://github.com/microsoft/WSL/issues/42381)
  (ext4 stall on 3.0.5); the 2.7.14 installer stays on the WSL releases page for a rollback. Gate: a WSL release.
- **Move games to a second SSD.** Games use about 195 GB of the 475 GB C: drive. The ANV15-51 has a free M.2 2280
  slot (PCIe Gen 3); 2 TB is safe, 4 TB is reported to work. Steam (Settings → Storage) and Battle.net can move
  installed games without re-downloading. Gate: the user buys a drive.
- **Decide on unused installs and leftovers.** Heroes of the Storm (15.5 GB); the 1.2 GB of upstream clones in WSL
  `~/moodle-vpl-staging` (the setup is saved in `Pedro-V/moodle-vpl-staging`); the unmerged `feat/uploader-env-vars`
  branch of `comp0197` (main is 55 commits ahead); the stray Vim swap file `editor/vim/aux/.swp` in the WSL clone
  (2026-06-24, no file name). Gate: the user decides.
