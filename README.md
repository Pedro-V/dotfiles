# configs

Configs for my Unix experience, by theme.

Windows system tweaks (registry, debloat, scheduled tasks) live in [`windows/`](windows/README.md).
Arch system config (`/etc` files and maintenance timers) lives in [`arch/`](arch/README.md).

In case you want to make symlinks, the `link_maker.py` script automatically
makes some of them.

`~/.gitconfig` is generated instead of linked: `link_maker.py` writes it from `git/gitconfig` followed by the
machine-only `~/.gitconfig.local`. Sandboxed agents such as Antigravity's terminal sandbox may read that exact path
and nothing in this repository, so an `[include]` or a symlink here makes every git command fail. The PowerShell
profile and `bashrc` regenerate it at shell start when either source is newer (`link_maker.py --generated-only`),
so an edit or a pull takes effect in the next shell. It refuses to overwrite a `~/.gitconfig` that
`git config --global` changed, and says so at the first shell start after a source changes: move that line into a
source, then run `link_maker.py` (or pass `--overwrite-all` to drop it). A `~/.gitconfig` that is a symlink into
`git/gitconfig` holds nothing of its own, so `link_maker.py` (including the shell-start run) replaces it without asking.

The shared `git/gitconfig` sets no `user.email` and sets `user.useConfigOnly`, so git refuses to commit in a clone
that has no e-mail of its own. Give each clone its identity (`git config --local user.email ...`), or put a default
`[user] email` in a machine's `~/.gitconfig.local` where every clone should use the same one. An empty `email =`
there doesn't help: git then commits with an empty address. `link_maker.py` warns when neither file sets a default.

The shared `git/gitconfig` also scans what is staged for keys and tokens before every commit, with
[gitleaks](https://github.com/gitleaks/gitleaks) and beside each repository's own hooks. It needs git 2.54 or later;
an older git ignores it. A machine without gitleaks commits with a warning: install it with `arch/apply.sh`,
`windows/apply.ps1 -Modules gitleaks`, or a package manager. For a false positive, put `gitleaks:allow` in a comment on
that line.

On Windows the PowerShell profile is a stub too: `link_maker.py` writes a one-line `Microsoft.PowerShell_profile.ps1`
into the real Documents folder (read from the registry, often inside OneDrive, which does not sync symlinks reliably)
that dot-sources `shell/Microsoft.PowerShell_profile.ps1` from this repository. When the clone is inside the home
folder, the stub names it relative to `$HOME`, so PCs that share the stub through OneDrive write the same file as long
as each keeps its clone at the same place (`~\repos\dotfiles`). The stub is written only by a manual
`link_maker.py` run, never at shell start. VS Code's `settings.json`, `keybindings.json` and `chatLanguageModels.json`
are linked file by file, because its `User` folder also holds VS Code's own state. In WSL, `link_maker.py` skips
the desktop-only entries (VS Code's files and `gui/i3`): VS Code connected through Remote - WSL reads the Windows
settings.

Tests, all run by [CI](.github/workflows/tests.yml), whose actions Dependabot keeps current:

- `python -m unittest test_link_maker test_git_hooks` (the second needs gitleaks)
- `Invoke-Pester tests` for the Windows scripts and the PowerShell profile (Pester 5, PowerShell 7)
- `sh tests/arch-apply.sh` for `arch/`, as root in a throwaway `archlinux` container only, and `shellcheck arch/*.sh tests/*.sh`

[My `vimrc`](editor/vim/vimrc) uses [`minpac`](https://github.com/k-takata/minpac) as package manager and clones it at
the first start of Vim when it is missing.
