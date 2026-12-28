#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.11"
# dependencies = ["pyte==0.8.2"]
# ///
"""Shorten waits and remove private text from a cast. Fails if private text is still on any screen.

Usage: uv run --script prep.py IN.cast OUT.cast [--start MARK] [--max-gap 1.3]
         [--speed FROM:TO:0.55]... [--blank TEXT]... [--forbid TEXT]...

--speed plays the span between two marks faster (0.5 = twice as fast). --blank replaces TEXT with spaces.
Your user name and host name are always forbidden.
"""
import argparse, getpass, json, re, socket, sys, unicodedata
import pyte

ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
ap.add_argument('src'); ap.add_argument('dst'); ap.add_argument('--start')
ap.add_argument('--max-gap', type=float, default=1.3)
for o in ('--speed', '--blank', '--forbid'): ap.add_argument(o, action='append', default=[])
a = ap.parse_args()

head, *ev = [json.loads(l) for l in open(a.src)]
marks = {n: t for t, n in json.load(open(a.src + '.marks'))}
def at(name): return marks[name] if name in marks else sys.exit(f'no mark {name!r}; marks are: {", ".join(marks)}')
start = at(a.start) - 0.6 if a.start else 0
spans = [(at(f), at(t), float(x)) for f, t, x in (s.rsplit(':', 2) for s in a.speed)]
width = lambda s: sum(2 if unicodedata.east_asian_width(c) in 'WF' else 1 for c in s)

out, prev, t = [], start, 0.0
for ts, kind, d in ev:
    gap = min(max(ts - prev, 0), a.max_gap) if ts >= start else 0
    for lo, hi, x in spans:
        if lo < ts <= hi: gap *= x
    t += gap; prev = max(ts, start)
    for b in a.blank: d = d.replace(b, ' ' * width(b))
    # OSC 7 reports host name and full path; nothing on screen needs it.
    out.append([round(t, 3), kind, re.sub(r'\x1b\]7;[^\x07\x1b]*(\x07|\x1b\\)', '', d)])

# Check what a viewer sees, not only the bytes: apps can draw one word in several pieces.
forbid = [w.lower() for w in {getpass.getuser(), socket.gethostname().split('.')[0], *a.forbid, *a.blank} if w]
screen = pyte.Screen(head['width'], head['height']); stream = pyte.Stream(screen)
for ts, _, d in out:
    try: stream.feed(d)
    except Exception: pass
    seen = (d + '\n' + '\n'.join(screen.display)).lower()
    for w in forbid:
        if w in seen: sys.exit(f'private text {w!r} is visible at {ts} s: add --blank, or change the story')
with open(a.dst, 'w') as f:
    f.write(json.dumps(head) + '\n'); f.writelines(json.dumps(e) + '\n' for e in out)
print(f'{a.dst}: {t:.1f} s, {len(out)} events')
