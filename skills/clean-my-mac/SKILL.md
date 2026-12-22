---
name: clean-my-mac
description: |
  Find and delete files a Mac no longer needs: VM disks, Docker images, package stores, model caches, old videos, stale worktrees, data of uninstalled apps, test leftovers, broken symlinks and old logs. Surveys first, asks which groups to delete, then checks what was really freed.
  Use when: the user asks to delete unneeded files on the Mac, free disk space, see what is in ~/.cache or ~/Library/Caches, or remove small junk.
  Keywords: clean my mac, disk full, free space, macの不要なファイルを削除, 容量を空けたい, ゴミファイル, キャッシュを消したい.
metadata:
  version: "2.0.0"
---

# Clean My Mac

`SKILL_DIR=~/.agents/skills/clean-my-mac`. Run scripts with `python3` (the user's shell may be fish). For `~/.claude`, `~/.codex` and `~/.cursor`, use the `agent-home-cleanup` skill.

## Safety

- The survey deletes nothing. Delete only what the user picked, and only the part you described to them.
- Look inside every candidate before you name it. A folder in `~/.cache` can hold scripts and notes next to its models, and a review folder can hold decision logs next to its screenshots. If you find more than you described, delete the described part, keep the rest and say so.
- Never empty `~/.Trash` as a whole: the user's own items are in it.

## 1. Survey

Run these in parallel, one folder per command:

- `df -h /System/Volumes/Data` and `tmutil listlocalsnapshots /System/Volumes/Data`
- `du -xhd1 ~ | sort -rh | head -40`, then `dust -b -c -d 3 -n 20 <folder>` on each big one, including `~/Library/*`
- `docker system df`, `xcrun simctl list devices unavailable`, and the list command of each VM tool

`du` counts APFS clones more than once, so report its sizes as an upper bound.

## 2. Check each candidate

Read [references/targets.md](references/targets.md) for the kinds you found. For each candidate, learn:

- **In use?** `lsof +D <folder>`, running processes, VM state, last write date.
- **Can it come back?** Re-download, rebuild, or gone for good.
- **Unsaved work?** Uncommitted files, unpushed commits, open PRs.

Keep without asking: running VMs, worktrees with unpushed commits or an open PR, named Docker volumes, app updates waiting to install. List them as kept.

## 3. Ask once

Send one multi-select question set, grouped as: can be fetched again, VMs, work records, old versions. Each option states the path, size, last write date and what is lost. Mark as recommended only what can be fetched again.

## 4. Delete

- Use the tool that owns the data (table in `references/targets.md`), not `rm`, when there is one.
- Check state again right before each delete: skip a worktree or folder that changed since the survey.
- Run independent deletes in parallel.

## 5. Small leftovers

```bash
python3 $SKILL_DIR/scripts/leftovers.py --out /tmp/leftovers.tsv   # read-only
python3 $SKILL_DIR/scripts/stage.py /tmp/leftovers.tsv             # dry run, `safe` rows only
python3 $SKILL_DIR/scripts/stage.py /tmp/leftovers.tsv --apply     # move to ~/.Trash/clean-my-mac-<stamp>/
```

`review` rows are data of apps that look uninstalled. Look inside, ask the user, then change the first column of approved rows to `safe` and stage again. Undo with `stage.py --restore <staging>/MANIFEST.tsv`.

When one test suite left many files, name the test that still creates them.

## 6. Verify and report

- Compare `df` before and after. If free space did not grow, a Time Machine local snapshot still holds the data: say so, and give `tmutil deletelocalsnapshots <date>`. Run it only when the user asks, because the deleted files cannot be recovered after it.
- Check that what stayed still works: containers, VMs, CLIs, and `node_modules` of one project per store you pruned.
- Report before and after per item, what you kept and why, and what the user will have to download or rebuild.
