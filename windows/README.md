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

**Note:** the `nvidia` module's scheduled task embeds this checkout's absolute path. If you move the repo, re-run `.\apply.ps1 -Modules nvidia` to re-point it.

## Modules (`apply.ps1`)
| Module | What it does | Portable? |
|---|---|---|
| `search` | Disables Bing/web results in Start-menu search (local search unaffected) | ✅ any Win11 |
| `wsl` | Writes `~/.wslconfig` — caps WSL2 RAM (`6GB`) + auto memory-reclaim | ✅ any machine w/ WSL |
| `debloat` | Removes **and deprovisions** a list of Store bloat apps (Xbox app, Phone Link, Office nag, Get Help, Bing News/Weather, Solitaire, Clipchamp, Feedback Hub, Quick Assist) | ✅ list is editable |
| `nvidia` | Deletes NVIDIA App driver downloads (about 4 GB per driver) once that driver or a newer one is installed, now **and** weekly | ✅ if NVIDIA present |

Edit the config block at the top of `apply.ps1` (`$WslMemory`, `$DebloatAppx`, …) to taste.

## Files
| File | |
|---|---|
| `apply.ps1` | Master orchestrator (modular, idempotent, elevated) |
| `nvidia-cache-clean.ps1` | Standalone NVIDIA driver-download cleaner (also run by the weekly task; `-WhatIf` previews) |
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
