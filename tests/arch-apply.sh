#!/bin/sh
# Tests arch/apply.sh and arch/status.sh as on a fresh WSL distro. Run as root in a throwaway archlinux container only:
# it installs packages, writes to /etc and /mnt/c, and puts stand-ins for the programs a container lacks in front of PATH.
set -eu

[ -f /.dockerenv ] || [ -f /run/.containerenv ] || { echo "run this in a container" >&2; exit 1; }
repo=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
fail() { echo "FAIL: $1" >&2; exit 1; }

# A fresh install has neither cmp nor a package database.
if pacman -Q diffutils > /dev/null 2>&1; then pacman -Rdd --noconfirm diffutils; fi
rm -rf /var/lib/pacman/sync

mkdir "$work/bin"
stand_in() { printf '#!/bin/sh\n%s\n' "$2" > "$1"; chmod +x "$1"; }
# Logs its calls. Knows every unit but man-db's, and no unit has failed.
stand_in "$work/bin/systemctl" "echo \"\$*\" >> $work/systemctl.log
case \"\$*\" in 'cat man-db.timer') exit 1 ;; esac"
stand_in "$work/bin/systemd-detect-virt" 'echo wsl'
stand_in "$work/bin/wslpath" 'echo /mnt/c/state'
mkdir -p /mnt/c/Windows/System32
stand_in /mnt/c/Windows/System32/cmd.exe "printf 'C:\\\\Users\\\\x\\\\AppData\\\\Local\\r\\n'"
PATH=$work/bin:$PATH
export PATH

sh "$repo/arch/apply.sh" > "$work/first.log" || { cat "$work/first.log"; fail "the first run failed"; }
grep '^installed\|^unchanged\|^skipped' "$work/first.log"
command -v cmp paccache gitleaks > /dev/null || fail "a package is missing"
grep -q '^enable --now fstrim.timer paccache.timer docker-image-prune.timer$' "$work/systemctl.log" || fail "timers not enabled"

files=$(cd "$repo/arch" && find root root-wsl -type f | wc -l)
expected=$((files + 2))  # and the two dotfiles-status units
[ "$(grep -c '^installed' "$work/first.log")" -eq "$expected" ] || fail "the first run did not install $expected files"
for tree in root root-wsl; do
  (cd "$repo/arch/$tree" && find . -type f) | while read -r file; do
    cmp "$repo/arch/$tree/$file" "/$file" || fail "/$file differs"
  done
done
if grep -n '@[A-Z_]*@' /etc/systemd/system/dotfiles-status.*; then fail "a placeholder is left"; fi

sh "$repo/arch/apply.sh" > "$work/second.log" || { cat "$work/second.log"; fail "the second run failed"; }
if grep '^installed' "$work/second.log"; then fail "the second run installed files again"; fi
[ "$(grep -c '^unchanged' "$work/second.log")" -eq "$expected" ] || fail "the second run did not report $expected unchanged files"

echo changed >> /etc/systemd/journald.conf.d/size.conf
sh "$repo/arch/apply.sh" > "$work/third.log"
[ "$(grep '^installed' "$work/third.log")" = "installed  /etc/systemd/journald.conf.d/size.conf" ] || fail "a changed file was not restored alone"

# status.sh: a job with a success, one without, and one that is not installed.
git config --global --add safe.directory "$repo"
mkdir -p /var/lib/dotfiles/success
touch -d @1700000000 /var/lib/dotfiles/success/fstrim
sh "$repo/arch/status.sh" "$work/status.txt"
grep '^job=\|^link_exit=\|^failed=' "$work/status.txt"
grep -q '^job=fstrim.service 1700000000 [1-9][0-9]*$' "$work/status.txt" || fail "fstrim's success is not reported"
grep -q '^job=paccache.service 0 [1-9][0-9]*$' "$work/status.txt" || fail "paccache should have no success yet"
if grep '^job=man-db' "$work/status.txt"; then fail "man-db is not installed"; fi
echo "ok"
