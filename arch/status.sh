#!/bin/sh
# Writes this install's state to a file for windows/health-check.ps1, one key=value per line:
#   generated=<epoch>   when the file was written
#   head=<commit>       HEAD of this clone
#   dirty=<count>       changed or untracked files in this clone
#   timer=<unit> <epoch of its last run, or of when it was first enabled, or 0 if it never started>
#   failed=<unit>       one line per failed systemd unit
#   link=<line>         output of link_maker.py --dry-run
#   link_exit=<code>
# Usage: status.sh [--after-boot] FILE
# --after-boot writes the file at once, as WSL can stop an idle distro within seconds, then again when boot and
# the jobs that timers started with it have finished, so a unit that failed in them is included.
set -eu

after_boot=
if [ "${1:-}" = --after-boot ]; then after_boot=1; shift; fi
[ $# -eq 1 ] || { echo "usage: status.sh [--after-boot] FILE" >&2; exit 2; }
file=$1
repo=$(cd "$(dirname "$0")/.." && pwd)

write_status() {
  tmp=$file.$$
  trap 'rm -f "$tmp"' EXIT
  {
    echo "generated=$(date +%s)"
    echo "head=$(git -C "$repo" rev-parse HEAD)"
    echo "dirty=$(git -C "$repo" status --porcelain | wc -l)"
    # The timers that apply.sh enables or that root-wsl/ adjusts; each runs weekly or more often. man-db may not be
    # installed. systemd creates a persistent timer's stamp when it first starts and touches it at each run.
    for timer in fstrim.timer paccache.timer docker-image-prune.timer man-db.timer archlinux-keyring-wkd-sync.timer; do
      systemctl cat "$timer" > /dev/null 2>&1 || continue
      echo "timer=$timer $(stat -c %Y "/var/lib/systemd/timers/stamp-$timer" 2>/dev/null || echo 0)"
    done
    systemctl list-units --failed --plain --no-legend | sed 's/^ */failed=/'
    code=0
    links=$(python3 "$repo/link_maker.py" --dry-run --color never 2>&1) || code=$?
    printf '%s\n' "$links" | sed 's/^/link=/'
    echo "link_exit=$code"
  } > "$tmp"
  mv -f "$tmp" "$file"
}

write_status
if [ -n "$after_boot" ]; then
  # Exits non-zero when a unit failed, which the second write records.
  timeout 600 systemctl is-system-running --wait > /dev/null || true
  write_status
fi
