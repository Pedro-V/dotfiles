# arch

System config for the Arch install (currently the `archlinux` WSL distro). `root/` mirrors `/`;
`root-wsl/` holds files installed only when `systemd-detect-virt` reports `wsl`.

```sh
sudo sh arch/apply.sh
```

`apply.sh` installs the packages it needs (with a full `pacman -Syu` when one is missing), copies both trees into
place (skipping files that already match), and enables the timers and, under WSL, the status service. Re-run it after
editing any file here or moving the clone. On a new WSL distro, launch it once first: that creates pacman's keyring.

| File | Effect |
|---|---|
| `systemd/system/paccache.service.d/keep-two.conf` | Weekly `paccache.timer` keeps the last 2 versions of each package and drops cached packages that are no longer installed |
| `systemd/journald.conf.d/size.conf` | Caps the systemd journal at 200 MB |
| `systemd/system/docker-image-prune.{service,timer}` | Weekly: removes Docker images that no container uses and are older than 30 days. Starts Docker for the run, since `docker.service` is not enabled at boot |
| `docker/daemon.json` | Moves Docker's bridge (`10.200.0.0/24`) and new networks (`10.201.0.0/16`) out of its default `172.17.0.0/16`, where WSL can also place its NAT network (`windows/apply.ps1 -Modules wsl` pins that elsewhere) |
| `systemd/system/{fstrim,paccache,docker-image-prune,man-db,archlinux-keyring-wkd-sync}.service.d/record-success.conf` | Dates a file in `/var/lib/dotfiles/success/` after each successful run, so `status.sh` can report a job that starts but never finishes |
| `systemd/system/fstrim.{timer,service}.d/wsl.conf` (WSL only) | Lets the weekly `fstrim.timer` run under WSL, which systemd treats as a container, and runs a missed week at boot rather than up to 100 minutes later, since WSL stops an idle distro within seconds. Trimming lets `wsl --manage <distro> --compact` return freed space to Windows (see `windows/wsl-compact.ps1`) |
| `systemd/system/{man-db,archlinux-keyring-wkd-sync}.timer.d/wsl.conf`, `archlinux-keyring-wkd-sync.service.d/wsl.conf` (WSL only) | Runs a missed daily manual-page index or weekly signing-key refresh at boot, instead of after a random delay of up to 12 hours or a week. A key refresh takes about 3 minutes; one that WSL cuts short is tried again at the next boot |
| `dotfiles-status.{service,path}.in` (WSL only) | At each boot, and when HEAD of this clone moves, runs `status.sh` as the owner of this clone. It writes failed units, the last success of each maintenance job, link drift and the clone's commit to `%LOCALAPPDATA%\dotfiles\state\arch-status.txt`, which `windows/health-check.ps1` reads without starting the distro |

Each timer run is logged in the journal:

```sh
systemctl list-timers fstrim.timer paccache.timer docker-image-prune.timer
journalctl -u fstrim -u paccache -u docker-image-prune --since -30d
```
