# Backlog

- **Push the local commits.** The commits after `5716451` (profile synced with the live copy and `Copy-AsList`,
  `link_maker.py` fixes, this backlog) are local only. Gate: the user approves the push.
- **Merge and link `~/.gitconfig`.** It is a plain file, not a link, and differs from `git/gitconfig` (the repo side
  has about 40 more lines). Merge the two, then run `python link_maker.py` (it backs up the old file). Gate: the
  user decides which lines to keep.
- **Catch link drift automatically.** The profile had silently become a plain copy. Add a weekly scheduled task
  that runs `python link_maker.py --dry-run --color never` and shows a desktop notification when any line starts
  with `[would]`. Gate: the user approves the scheduled task.
