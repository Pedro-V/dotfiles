# Backlog

- **Move personal items out of this public repository.** This backlog and `notes/` mix dotfiles work with home and
  hardware items. Next: move the games, HotS and router items and `notes/network.md` to a private repository
  (`my-stuff`), and decide whether to rewrite this repository's history, which keeps the old text. Recommended: move
  them now, and rewrite only if the details matter. Gate: the user's decision.
- **Scan commits for secrets on every machine.** Nothing here stops a key or token from being committed. Next: a global
  `pre-commit` hook that runs `gitleaks git --staged` and then the repository's own hook, because `core.hooksPath`
  replaces it, with one test that commits a fake token and one that commits a clean file. Gate: none.
- **Watch `ai-config` for drift too.** On 2026-12-21 its clone on this PC was 210 commits behind `origin/main`, last
  updated on 2026-12-01, so the skills and agent instructions in use here were 3 weeks old. Next: give
  `Get-CloneFindings` a list of clones (dotfiles and `ai-config`) and name the clone in each finding. Gate: none.
- **Make `apply.ps1` report failures.** `Invoke-Debloat` has empty `catch {}` blocks, a scheduled task that cannot be
  registered only prints a line, and the script always ends with a green "Baseline applied". Next: collect each
  module's errors, print them at the end and exit 1 if there are any, with a Pester test for a failing module. Do it
  before the fresh-install test, so that test can show a failure. Gate: none.
- **Test `arch/apply.sh` in CI.** Only the Windows scripts and `link_maker.py` have tests there; two bugs on fresh
  installs surfaced only in a manual run on 2026-12-21. Next: a job in an `archlinux` container without `diffutils`
  or a package database, with a stand-in `systemctl`, that runs `apply.sh` twice and expects `unchanged` for every
  file the second time, plus `shellcheck` on `arch/*.sh`. Gate: none.
- **Record when Arch's maintenance jobs succeed, not only when their timers fire.** `status.sh` reads timer stamps,
  which systemd touches at the start of a run ([notes](notes/wsl.md)), so a key refresh that WSL cuts short every
  time looks healthy. Next: a drop-in per job with `ExecStartPost=` that touches a success file, which `status.sh`
  reports instead; the health check then reports a job without a success for 15 days. Gate: none.
- **Warn when git has no e-mail.** Regenerating `~/.gitconfig` on 2026-12-21 left 21 clones on this PC unable to
  commit, with no message until the next commit. Next: `link_maker.py` prints a warning when neither
  `git/gitconfig` nor `~/.gitconfig.local` sets `user.email`, with a test for both cases. Gate: none.
- **Split `health-check.ps1` into one file per check.** It holds seven checks, listed again in its header and in one
  long table cell of `windows/README.md`, and an exception in one check ends the whole run. Next: first make the
  runner turn an exception into a finding and go on; then move each check to `windows/checks/<name>.ps1` with a
  one-line summary that the README lists. Gate: none.
- **Report disk encryption that is off or suspended.** Firmware and Windows updates can leave BitLocker suspended, and
  nothing here would notice. Next: a health check finding when the Explorer shell property
  `System.Volume.BitLockerProtection` of C: isn't 1, which needs no elevation, and when `UEFISecureBootEnabled` under
  `HKLM:\SYSTEM\CurrentControlSet\Control\SecureBoot\State` isn't 1, with a Pester test for each. On 2026-12-22 the
  property read 1 on a drive that `manage-bde` showed as fully encrypted with protection on; the value for a suspended
  drive is still to be read. Gate: the split of `health-check.ps1` above.
- **Confirm the first unattended runs of the changed jobs.** `NvidiaCacheClean` was refused on 2026-12-20 because the
  laptop was on battery; its new settings have only had a manual start. `man-db.service` runs only on AC power and has
  not run since its timer was changed. Next: the task ran on or after 2026-12-27 with result 0, and
  `journalctl -u man-db` in Arch shows a finished run. Gate: on or after 2027-01-05.
- **Install NVIDIA driver 621.47.** It has been downloaded since 2026-12-06 (3.92 GB) and the cleanup keeps it because
  621.40 is still installed. Installing it frees that space at the next weekly run. Gate: the user installs it.
- **Run `link_maker.py` once on each other machine.** After pulling, `python link_maker.py` writes the
  Windows profile stub into the real Documents folder and links VS Code's files one by one; a `~/.gitconfig`
  that links to `git/gitconfig` switches to the generated file by itself at shell start. An include-based
  `~/.gitconfig` still needs its own lines (paths, `safe.directory`, `sshCommand`) moved into
  `~/.gitconfig.local` first; compare `git config --global --includes --list` before and after. Since `7533b4c` the
  shared file has no e-mail, so every clone there refuses to commit until it has one: on a personal machine, set
  `[user] email` in `~/.gitconfig.local`; on a work machine, set it per clone. The Windows PC and its WSL Arch clone
  are done. Gate: the next session on another machine.
- **Watch WhatsApp Web at its 2 GB cap.** Unknown how it behaves when writes hit the quota. Next: check that its
  storage stays at or under 2 GB and media still loads; if media fails, raise `fixedLimit` in
  `windows/firefox-user.js` or drop the cap. Gate: on or after 2027-01-05, or when its storage nears 2 GB.
- **Confirm the first scheduled WSL compaction.** `WslCompact` last compacted on 2026-12-01, so the next is due on
  or after 2026-12-31. Next: `wsl-compact.log` has a `compacted` line, not `FAILED` or a run of `skipped`.
  Gate: on or after 2027-01-02.
- **Test `windows/apply.ps1` on a fresh install.** It ran only on this machine, where everything was already in
  place; the `search`, `wsl` and `debloat` modules were not re-run on 2026-12-01, and the `wsl` module's NAT step has
  only run where the network was already set, and not since its `hnsdiag` parsing moved into `Select-StaleWslNetwork`
  (covered by Pester tests on real `hnsdiag` output). `arch/apply.sh` passed on a fresh WSL distro on 2026-12-21.
  Gate: the next fresh Windows setup (or a throwaway VM).
- **Revisit sparse VHDs when WSL drops "experimental".** On WSL 3.0.5, `--set-sparse` is still experimental, with
  open reports of host-space leaks ([#42179](https://github.com/microsoft/WSL/issues/42179)) and corruption when
  the host disk fills ([#41837](https://github.com/microsoft/WSL/issues/41837)). If both are fixed, sparse plus the
  weekly `fstrim` could replace `WslCompact`. Also watch [#42381](https://github.com/microsoft/WSL/issues/42381)
  (ext4 stall on 3.0.5); the 2.7.14 installer stays on the WSL releases page for a rollback. Both sparse issues were
  still open on 2026-12-21, and the 3.1.0 pre-release notes list no sparse fix. Gate: the next stable WSL release.
- **Move games to a second SSD.** Games use about 195 GB of the 475 GB C: drive. The ANV15-51 has a free M.2 2280
  slot (PCIe Gen 3); 2 TB is safe, 4 TB is reported to work. Steam (Settings → Storage) and Battle.net can move
  installed games without re-downloading. Until then, uninstalling unplayed games frees the most space; the largest
  on 2026-12-01 were World of Warcraft (52 GB), LEGO Batman: Legacy of the Dark Knight (45 GB), Dispatch (23 GB)
  and Heroes of the Storm (15.5 GB). Gate: the user buys a drive, or picks games to remove.
- **Check a real paste of `Copy-MarkdownAsHtml` in Teams and Outlook.** `2a700b0` puts an empty paragraph
  (`<p>&nbsp;</p>`) between blocks and escapes raw HTML; only the HTML output was tested (Pester). *Inference*:
  Teams keeps the empty paragraph, and Outlook may show a double gap because it also adds `<p>` margins. Next: paste
  a message with paragraphs, a list and `<data>` into each. If Outlook doubles the gap, add a `-Target Teams|Outlook`
  parameter that leaves out the empty paragraph for Outlook. Outlook on the web froze when driven through Claude in
  Chrome on 2026-12-21, so check it by hand. Gate: the next message pasted with it.
- **Confirm HotS plays smoothly on DEBOASTAY2G.** The 5 GHz radio of the Claro router stalls every 5 s; the
  2.4 GHz network measured clean (`notes/network.md`), but not yet during a match. Next: play a match on
  DEBOASTAY2G; if it still feels sluggish every ~30 s, rerun the 200 ms gateway probe during the match. Gate: the
  next match.
- **Fix or route around the router's 5 GHz stalls.** Next: restart the router, then rerun the probe on DEBOASTAY5G.
  Stalls back at once mean firmware or settings: in the web UI turn off band steering ("Wi-Fi unificado"/smart
  connect) and fix the 5 GHz channel (36 or 44) at 80 MHz; if that fails, ask Claro (106 21) for a firmware update
  or a swap. Stalls gone mean state built up over uptime: report it to Claro anyway. Until fixed, game on
  DEBOASTAY2G or a cable. Gate: the user restarts the router or logs in.
- **Delete the stale `.gitmodules`.** It names `editor/vim/pack/minpac/opt/minpac`, which is no longer a submodule in the
  index. Next: decide whether Vim still needs minpac; if so, add it again over `https://`, so that a machine without a
  GitHub key can clone it. Gate: none.
