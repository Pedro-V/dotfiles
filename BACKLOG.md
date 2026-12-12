# Backlog

- **Run `link_maker.py` once on each other machine.** After pulling, `python link_maker.py` writes the
  Windows profile stub into the real Documents folder and links VS Code's files one by one; a `~/.gitconfig`
  that links to `git/gitconfig` switches to the generated file by itself at shell start. An include-based
  `~/.gitconfig` still needs its own lines (paths, `safe.directory`, `sshCommand`) moved into
  `~/.gitconfig.local` first; compare `git config --global --includes --list` before and after. The Windows PC and
  its WSL Arch clone are done. Gate: the next session on another machine.
- **Watch WhatsApp Web at its 2 GB cap.** Unknown how it behaves when writes hit the quota. Next: check that its
  storage stays at or under 2 GB and media still loads; if media fails, raise `fixedLimit` in
  `windows/firefox-user.js` or drop the cap. Gate: on or after 2027-01-05, or when its storage nears 2 GB.
- **Confirm the first scheduled WSL compaction.** `WslCompact` last compacted on 2026-12-01, so the next is due on
  or after 2026-12-31. Next: `wsl-compact.log` has a `compacted` line, not `FAILED` or a run of `skipped`.
  Gate: on or after 2027-01-02.
- **Confirm fstrim runs at a real Arch boot.** `b88fb7c` set `RandomizedDelaySec=0`; it was checked only by
  restarting the timer on 2026-12-08. Next: `journalctl -u fstrim --since 2026-12-14` shows a run within a minute of
  the first boot after Monday 2026-12-14. Gate: on or after 2026-12-15.
- **Make the health check see Arch timers that never fire.** It reads only `systemctl --failed`, so a timer that
  never runs (fstrim, until 2026-12-08) stays invisible, and it reads Arch only when the distro happens to be
  running at check time, which WSL's idle shutdown makes rare. Next: a boot-time service in Arch writes its status
  (failed units, each weekly timer's last trigger, link drift) to `%LOCALAPPDATA%\dotfiles\state\arch-status.txt`
  through `/mnt/c`; the Windows check reads that file and reports a timer not triggered for 8 days, failed units,
  or a status older than 14 days. Gate: none.
- **Report clones out of step with `origin`.** Two commits sat unpushed after the 2026-12-01 session and surfaced
  only when a push was rejected on 2026-12-08. Next: the health check runs `git fetch` and reports a Windows or Arch
  clone that is ahead of or behind `origin/main`, or has uncommitted changes. Gate: none.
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
- **Confirm HotS plays smoothly on DEBOASTAY2G.** The 5 GHz radio of the Claro router stalls every 5 s; the
  2.4 GHz network measured clean (`notes/network.md`), but not yet during a match. Next: play a match on
  DEBOASTAY2G; if it still feels sluggish every ~30 s, rerun the 200 ms gateway probe during the match. Gate: the
  next match.
- **Fix or route around the router's 5 GHz stalls.** Next: restart the router, then rerun the probe on DEBOASTAY5G.
  Stalls back at once mean firmware or settings: in the web UI turn off band steering ("Wi-Fi unificado"/smart
  connect) and fix the 5 GHz channel (36 or 44) at 80 MHz; if that fails, ask Claro (106 21) for a firmware update
  or a swap. Stalls gone mean state built up over uptime: report it to Claro anyway. Until fixed, game on
  DEBOASTAY2G or a cable. Gate: the user restarts the router or logs in.
