# dotfiles

- Push `main` to `origin` right after each commit when it fast-forwards, without asking. Two clones (Windows
  `~\repos\dotfiles`, Arch `~/repos/dotfiles`) share `origin`, and a commit left unpushed makes the other clone
  drift. After pushing, fast-forward the other clone if it has no local changes.
