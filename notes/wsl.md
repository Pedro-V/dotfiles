# WSL

## Background jobs in an idle distro (measured 2026-12-21, WSL 3.0.5)

- An idle distro stops 10 to 15 s after the last `wsl.exe` process exits. A running systemd service does not keep it
  up: `archlinux-keyring-wkd-sync.service`, which needs about 156 s, was ended partway.
- The stop is clean: systemd sends SIGTERM and runs `ExecStopPost=`. `wsl --terminate` does the same.
- A timer's stamp in `/var/lib/systemd/timers/` is touched when the timer fires, not when its job succeeds, so a job
  cut short counts as run until the next period. A job that takes more than a few seconds needs a way to be tried
  again, as in `arch/root-wsl/etc/systemd/system/archlinux-keyring-wkd-sync.service.d/wsl.conf`.
- `RandomizedDelaySec=` on a persistent timer also delays its catch-up run at boot, so under WSL the job rarely runs.
- The laptop's battery is visible inside WSL, so `ConditionACPower=true` (`man-db.service`) skips the job on battery.

## Testing on a fresh distro

`wsl --install archlinux --name <test name> --no-launch` adds a second Arch without changing the default distro, and
`wsl --unregister <test name>` deletes it. `--no-launch` skips the first-launch setup, so run
`bash /usr/lib/wsl/first-setup.sh` as root to create pacman's keyring. `arch/apply.sh` in the test distro writes to the
same `arch-status.txt` as the real one: delete that file afterwards, and the next Arch boot writes it again.
