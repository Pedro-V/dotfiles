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

# Fills in dotfiles-status.{service,path}.in: the owner of this clone runs the service, and it writes to the state
# folder of the Windows user, which windows/health-check.ps1 reads.
install_status_service() {
  appdata=$(cd /mnt/c && /mnt/c/Windows/System32/cmd.exe /d /c 'echo %LOCALAPPDATA%' 2>/dev/null | tr -d '\r') || true
  case $appdata in
    ?:\\*) ;;
    *) echo "skipped    dotfiles-status: could not read %LOCALAPPDATA% from Windows" >&2; return 0 ;;
  esac
  state_dir=$(wslpath -u "$appdata")/dotfiles/state
  mkdir -p "$state_dir"
  unit=$(mktemp)
  for name in dotfiles-status.service dotfiles-status.path; do
    sed -e "s|@USER@|$(stat -c %U "$here")|" -e "s|@REPO@|$(dirname "$here")|" -e "s|@STATE_DIR@|$state_dir|" \
      "$here/$name.in" > "$unit"
    dest=/etc/systemd/system/$name
    if cmp -s "$unit" "$dest"; then
      echo "unchanged  $dest"
    else
      install -D -m 644 "$unit" "$dest"
      echo "installed  $dest"
    fi
  done
  rm -f "$unit"
  systemctl daemon-reload
  systemctl enable dotfiles-status.service dotfiles-status.path
  systemctl restart dotfiles-status.service dotfiles-status.path
}

[ "$(id -u)" -eq 0 ] || { echo "run as root" >&2; exit 1; }

# pacman-contrib has paccache, diffutils has cmp; status.sh and link_maker.py need git and python, and the pre-commit
# hook in git/gitconfig needs gitleaks. -Syu because a
# fresh install has no package database yet, and Arch does not support refreshing it without upgrading.
packages='pacman-contrib diffutils git python gitleaks'
# shellcheck disable=SC2086
pacman -Q $packages > /dev/null 2>&1 || pacman -Syu --needed --noconfirm $packages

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

if [ "$(systemd-detect-virt 2>/dev/null || true)" = wsl ]; then
  install_status_service
fi

systemctl list-timers fstrim.timer paccache.timer docker-image-prune.timer --no-pager
