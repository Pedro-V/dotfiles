#!/bin/sh
# Installs this repo's Arch system config. Run as root: sudo sh arch/apply.sh
# Idempotent: files already matching the repo are left alone.
set -eu

here=$(cd "$(dirname "$0")" && pwd)

install_tree() {
  src=$1
  (cd "$src" && find . -type f | sort) | while read -r rel; do
    dest="/${rel#./}"
    if cmp -s "$src/$rel" "$dest"; then
      echo "unchanged  $dest"
    else
      install -D -m 644 "$src/$rel" "$dest"
      echo "installed  $dest"
    fi
  done
}

[ "$(id -u)" -eq 0 ] || { echo "run as root" >&2; exit 1; }

pacman -S --needed --noconfirm pacman-contrib

install_tree "$here/root"
if [ "$(systemd-detect-virt 2>/dev/null || true)" = wsl ]; then
  install_tree "$here/root-wsl"
fi

systemctl daemon-reload
systemctl restart systemd-journald
systemctl enable --now fstrim.timer paccache.timer docker-image-prune.timer
# A running Docker daemon only reads daemon.json at start.
if systemctl is-active --quiet docker; then
  systemctl restart docker
fi

systemctl list-timers fstrim.timer paccache.timer docker-image-prune.timer --no-pager
