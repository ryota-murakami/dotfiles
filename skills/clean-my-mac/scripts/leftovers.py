#!/usr/bin/env python3
"""List small leftover files on this Mac. Read-only.

Writes TSV rows: tier, group, last write date, bytes, path.
  safe   = test leftovers, dead links, old temp files and logs
  review = data whose app looks uninstalled; look inside and ask first

Usage: leftovers.py --out FILE
"""
import argparse
import os
import plistlib
import re
import shutil
import time
from collections import Counter
from pathlib import Path

HOME = Path.home()
LIB = HOME / "Library"
SUPPORT = LIB / "Application Support"
NOW = time.time()
HOUR, DAY = 3600, 86400
UUID = r"[0-9A-Fa-f]{8}(?:-[0-9A-Fa-f]{4}){3}-[0-9A-Fa-f]{12}"
BUNDLES = (".app", ".appex", ".xpc", ".framework", ".prefPane", ".systemextension")
# Agent homes belong to the agent-home-cleanup skill
SKIP_DIRS = {"node_modules", ".git", ".Trash", "Library", ".agents", ".claude", ".codex", ".cursor"}
# Folders macOS services own in Application Support, without a com.apple prefix
MACOS_FOLDERS = set("""AddressBook Animoji AppExit appplaceholdersyncd Automator Caches CallHistoryDB
CallHistoryTransactions CloudDocs contactsd ControlCenter CrashReporter DifferentialPrivacy DiskImages FaceTime
FileProvider homeenergyd icdd iCloud icloudmailagent identityservicesd Instruments IntelligenceFlow Knowledge
lifecycle locationaccessstored networkserviceproxy Spotlight tipsd""".split())


def age(path):
    return NOW - os.lstat(path).st_mtime


def size(path):
    """Bytes on disk for a file, link or folder; links are not followed."""
    if os.path.islink(path) or not os.path.isdir(path):
        return os.lstat(path).st_blocks * 512
    total = 0
    for folder, _, files in os.walk(path):
        for name in files:
            try:
                total += os.lstat(os.path.join(folder, name)).st_blocks * 512
            except OSError:
                pass  # File vanished while we walked
    return total


def installed_apps():
    """Return lower-case bundle IDs and simplified names of installed apps."""
    ids, names = set(), set()
    for root in ("/Applications", str(HOME / "Applications"), "/System/Applications", str(SUPPORT)):
        for folder, dirs, _ in os.walk(root):
            for name in dirs:
                if not name.endswith(BUNDLES):
                    continue
                # Helper bundles inside an app also own preferences and caches
                try:
                    with open(os.path.join(folder, name, "Contents/Info.plist"), "rb") as f:
                        ids.add(str(plistlib.load(f).get("CFBundleIdentifier", "")).lower())
                except Exception:
                    pass  # No readable Info.plist: match by name only
                if name.endswith(".app"):
                    names.add(simplify(name[:-4]))
            if folder.count("/") - root.count("/") >= 8:
                dirs[:] = []
    ids.discard("")
    return ids, names


def simplify(name):
    return re.sub(r"[^a-z0-9]", "", name.lower())


def test_preferences():
    pattern = re.compile(rf"^(.+?)[.-]{UUID}\.plist$")
    for entry in os.scandir(LIB / "Preferences"):
        match = pattern.match(entry.name)
        # Only suites named like tests: real apps also store per-UUID plists
        if match and re.search(r"tests?$|^scratch$|probe$", match[1], re.I) and age(entry.path) > HOUR:
            yield "safe", "test-preferences", entry.path


def home_links_and_temp():
    """Walk dot folders in the home folder, three levels deep."""
    for top in os.scandir(HOME):
        if top.name in SKIP_DIRS or not top.name.startswith(".") or not top.is_dir(follow_symlinks=False):
            continue
        for folder, dirs, files in os.walk(top.path):
            depth = folder.count("/") - top.path.count("/")
            for name in dirs + files:
                path = os.path.join(folder, name)
                # A link into Library/Caches comes back when its tool runs
                if os.path.islink(path) and not os.path.exists(path):
                    if not name.startswith("Singleton") and "/Library/Caches/" not in os.readlink(path):
                        yield "safe", "broken-symlink", path
                elif name in files and name.endswith(".tmp") and age(path) > DAY:
                    yield "safe", "temp", path
            dirs[:] = [] if depth >= 2 else [d for d in dirs if d not in SKIP_DIRS]


def support_temp():
    for path in SUPPORT.glob("*/.*.tmp"):
        if path.is_file() and age(path) > DAY:
            yield "safe", "temp", str(path)


def old_logs():
    for folder, _, files in os.walk(LIB / "Logs"):
        for name in files:
            path = os.path.join(folder, name)
            if name != ".DS_Store" and age(path) > 30 * DAY:
                yield "safe", "old-log", path


def orphaned_app_data():
    ids, names = installed_apps()
    owned = lambda i: any(i == k or i.startswith(k + ".") or k.startswith(i + ".") for k in ids)
    for sub in ("Preferences", "HTTPStorages", "WebKit", "Caches"):
        for entry in os.scandir(LIB / sub):
            ident = re.sub(r"\.(plist|binarycookies)$", "", entry.name).lower()
            if not re.match(r"^[a-z0-9-]+\.[a-z0-9_-]+\.", ident) or re.search(UUID, ident, re.I):
                continue
            if not ident.startswith(("com.apple.", "group.com.apple.")) and not owned(ident):
                yield "review", "app-data", entry.path
    for entry in os.scandir(SUPPORT):
        key = simplify(entry.name)
        if not entry.is_dir(follow_symlinks=False) or entry.name.startswith("com.apple") or not key or entry.name in MACOS_FOLDERS:
            continue
        # Command-line tools keep data here too
        if key in names or owned(entry.name.lower()) or shutil.which(entry.name.lower()):
            continue
        if any(min(len(key), len(n)) > 4 and (key in n or n in key) for n in names):
            continue
        yield "review", "app-data", entry.path


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--out", required=True, help="TSV file to write")
    out = parser.parse_args().out
    count, total = Counter(), Counter()
    with open(out, "w") as f:
        for finder in (test_preferences, home_links_and_temp, support_temp, old_logs, orphaned_app_data):
            try:
                for tier, group, path in finder():
                    bytes_ = size(path)
                    day = time.strftime("%Y-%m-%d", time.localtime(os.lstat(path).st_mtime))
                    f.write(f"{tier}\t{group}\t{day}\t{bytes_}\t{path}\n")
                    count[tier, group] += 1
                    total[tier, group] += bytes_
            except FileNotFoundError as e:
                print(f"skipped {finder.__name__}: {e.filename} not found")
    for key in sorted(count, reverse=True):
        print(f"{key[0]:7}{key[1]:18}{count[key]:7} items {total[key] / 2**20:9.1f} MB")
    print(f"wrote {out}")


if __name__ == "__main__":
    main()
