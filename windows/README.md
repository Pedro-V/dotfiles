# windows

Version-controlled, reproducible Windows baseline. "Dotfiles for Windows." Clone on any box, run one elevated command, get your setup.

## Quick start
```powershell
git clone https://github.com/Pedro-V/dotfiles ; cd dotfiles\windows
powershell -ExecutionPolicy Bypass -File .\apply.ps1          # elevated — runs all modules
# or pick modules:
.\apply.ps1 -Modules search,wsl
```
Every module is idempotent (safe to re-run). Some changes (WSL, search) fully apply after a reboot.

**Note:** the `nvidia`, `wsl-compact` and `health-check` scheduled tasks embed this checkout's absolute path. If you move the repo, re-run `.\apply.ps1 -Modules nvidia,wsl-compact,health-check` to re-point them.

## Modules (`apply.ps1`)
| Module | What it does | Portable? |
|---|---|---|
| `search` | Disables Bing/web results in Start-menu search (local search unaffected) | ✅ any Win11 |
| `wsl` | Writes `~/.wslconfig` — caps WSL2 RAM (`6GB`) + auto memory-reclaim — and pins WSL's NAT network to `172.29.144.0/20`, outside Docker's default `172.17.0.0/16` (needs no distro running) | ✅ any machine w/ WSL |
| `debloat` | Removes **and deprovisions** a list of Store bloat apps (Xbox app, Phone Link, Office nag, Get Help, Bing News/Weather, Solitaire, Clipchamp, Feedback Hub, Quick Assist) | ✅ list is editable |
| `nvidia` | Deletes NVIDIA App driver downloads (about 4 GB per driver) once that driver or a newer one is installed, now **and** weekly | ✅ if NVIDIA present |
| `storage-sense` | Turns Storage Sense on, runs it weekly and empties Recycle Bin items older than 30 days (by default it only runs when the disk is nearly full) | ✅ any Win11 |
| `wsl-compact` | Schedules `wsl-compact.ps1`: compacts the distro's disk file every 30 days, skipping days when a distro is running | ✅ WSL 3.0+ (`wsl --manage --compact`) |
| `health-check` | Schedules `health-check.ps1`: a weekly run of the [checks below](#health-checks) that shows a desktop message when one finds something | ✅ any Win11 |
| `gitleaks` | Installs [gitleaks](https://github.com/gitleaks/gitleaks), which the pre-commit hook in [`git/gitconfig`](../git/gitconfig) runs | ✅ any machine w/ winget |
| `firefox` | Installs `firefox-user.js` as `user.js` in the default profile: caps site storage at 10 GB, 2 GB per site. Sites granted persistent storage are exempt; block that permission per site (`Ctrl+I` → Permissions) | ✅ if Firefox present |

A module that fails doesn't stop the others: `apply.ps1` lists the errors at the end and exits 1.

Edit the config block at the top of `apply.ps1` (`$WslMemory`, `$DebloatAppx`, …) to taste.

Scheduled tasks log what they delete, compact, skip or fail to `%LOCALAPPDATA%\dotfiles\logs\` (`nvidia-cache-clean.log`, `wsl-compact.log`, `health-check.log`).

## Health checks
Each is a file in `checks/`, and its first line is the text here. A check that throws is reported as a finding, and the others still run.

| Check | Reports when |
|---|---|
| `links` | Dotfiles links drift from what link_maker.py would create. |
| `logs` | A task log has a FAILED line since the last check. |
| `tasks` | The NvidiaCacheClean or WslCompact task is missing or last failed. |
| `wsl-nat` | WSL's NAT network differs from the range that apply.ps1 pins. |
| `vms` | A VirtualBox VM has been powered off for 60 days or more (reported, never deleted). |
| `encryption` | BitLocker protection of C: or Secure Boot is off or suspended. |
| `clones` | The dotfiles or ai-config clone is ahead of or behind origin/main, or has uncommitted changes. |
| `arch` | In the Arch distro: link drift, clone drift, failed units, or a maintenance job without a recent success. |

The `arch` check reads the file that [`arch/status.sh`](../arch/README.md) writes at each boot, so it never starts the distro.

## Files
| File | |
|---|---|
| `apply.ps1` | Master orchestrator (modular, idempotent, elevated) |
| `nvidia-cache-clean.ps1` | Standalone NVIDIA driver-download cleaner (also run by the weekly task; `-WhatIf` previews) |
| `wsl-compact.ps1` | WSL disk compaction (run by the `WslCompact` task; `-Force` ignores the 30-day interval) |
| `health-check.ps1` | Weekly health check (run daily by the `DotfilesHealthCheck` task; `-Force` ignores the 7-day interval, `-NoNotify` shows no message) |
| `checks/` | The health checks, one file each |
| `log.ps1` | `Write-Log` and `Limit-Text`, dot-sourced by the three scheduled scripts: one stamped line per entry, the format the health check reads |
| `firefox-user.js` | Firefox prefs installed by the `firefox` module |
| `search-no-web-results.reg` | The search registry keys (imported by the `search` module) |
| `revert.reg` | Undo the search tweak → stock Windows search |

## What is intentionally NOT here (machine-specific — don't port blindly)
- **Pagefile size** — depends on the box's RAM/SSD.
- **Per-app startup disables** (Steam/Discord/EA/Epic/Check Point) — depends on what's installed.
- **App uninstalls** (Warsaw/Zoom/Citrix) and **WSL docker.service disable** — specific to this machine's software.

## Three ways to version Windows config (general)
1. **`.reg` files** — registry is plain text; `git` + `reg import`. Simplest for pure settings.
2. **PowerShell script** (this repo) — when you need logic (restart a service, remove appx, conditionals). Most flexible.
3. **winget Configuration (DSC YAML)** — Microsoft's declarative provisioning: `winget configure config.yaml` sets registry + installs packages idempotently. Best for codifying a *whole* machine.
