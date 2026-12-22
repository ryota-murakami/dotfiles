#!/usr/bin/env python3
"""Move the `safe` rows of a leftovers TSV to the Trash, with a manifest to undo it.

Usage:
  stage.py LIST.tsv             dry run
  stage.py LIST.tsv --apply     move to ~/.Trash/clean-my-mac-<stamp>/
  stage.py --restore MANIFEST   move everything back

Skips files that are open, gone, outside the home folder, or protected.
"""
import argparse
import os
import subprocess
import time
from pathlib import Path

HOME = str(Path.home())
# Whole areas that hold credentials, synced files or macOS state
PROTECTED = [f"{HOME}/{p}" for p in (
    ".ssh", ".gnupg", ".Trash", "Library/Keychains", "Library/Containers", "Library/Group Containers",
    "Library/Application Scripts", "Library/CloudStorage", "Library/Mobile Documents")]


def refusal(path):
    """Return why a path must stay, or None when it may move."""
    if not os.path.lexists(path):
        return "gone"
    if os.path.normpath(path) != path or not path.startswith(HOME + "/"):
        return "outside home"
    # Home itself, ~/X and ~/Library/X are too broad to be junk
    if len(Path(path).relative_to(HOME).parts) < 2 or os.path.dirname(path) == f"{HOME}/Library":
        return "too broad"
    if any(path == p or path.startswith(p + "/") for p in PROTECTED):
        return "protected"
    return None


def open_paths():
    result = subprocess.run(["lsof", "-nP", "-u", str(os.getuid()), "-Fn"], capture_output=True, text=True, errors="replace")
    return {line[1:] for line in result.stdout.splitlines() if line.startswith("n/")}


def stage(list_file, apply):
    with open(list_file) as f:
        rows = [line.rstrip("\n").split("\t") for line in f if line.startswith("safe\t")]
    opened = open_paths()
    # Every parent of an open file counts as open
    busy = {str(p) for o in opened for p in Path(o).parents} | opened
    target = f"{HOME}/.Trash/clean-my-mac-{time.strftime('%Y%m%d-%H%M%S')}"
    moved, bytes_ = [], 0
    for _, _, _, size, path in rows:
        reason = refusal(path) or ("open" if path in busy else None)
        if reason:
            print(f"skip ({reason}): {path}")
            continue
        destination = f"{target}/{os.path.relpath(path, HOME)}"
        if apply:
            os.makedirs(os.path.dirname(destination), exist_ok=True)
            try:
                os.rename(path, destination)
            except OSError as e:
                print(f"skip ({e.strerror}): {path}")
                continue
        moved.append((path, destination))
        bytes_ += int(size)
    if apply and moved:
        with open(f"{target}/MANIFEST.tsv", "w") as f:
            f.writelines(f"{a}\t{b}\n" for a, b in moved)
    print(f"{'moved' if apply else 'would move'} {len(moved)} items, {bytes_ / 2**20:.1f} MB")
    if apply and moved:
        print(f"manifest: {target}/MANIFEST.tsv")


def restore(manifest):
    back = 0
    with open(manifest) as f:
        for line in f:
            original, staged = line.rstrip("\n").split("\t")
            # Never overwrite a file an app created since
            if os.path.lexists(original) or not os.path.lexists(staged):
                print(f"skip: {original}")
                continue
            os.makedirs(os.path.dirname(original), exist_ok=True)
            os.rename(staged, original)
            back += 1
    print(f"restored {back} items")


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("list", nargs="?", help="TSV from leftovers.py")
    parser.add_argument("--apply", action="store_true", help="move the files (default: dry run)")
    parser.add_argument("--restore", metavar="MANIFEST", help="undo an earlier run")
    args = parser.parse_args()
    if args.restore:
        restore(args.restore)
    elif args.list:
        stage(args.list, args.apply)
    else:
        parser.error("pass a TSV from leftovers.py, or --restore MANIFEST")


if __name__ == "__main__":
    main()
