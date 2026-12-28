#!/usr/bin/env python3
"""Play a cast in the real Terminal.app of a cua macOS VM and fetch one window shot per changed frame.

Usage: shoot.py PLAY.cast --vm NAME --out FRAMES_DIR [--title todo] [--font-size 13] [--light]

Exit 3 means the VM shows a permission dialog: approve it as printed, then run the same command again.
"""
import argparse, json, pathlib, shutil, subprocess, sys, tempfile

ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
ap.add_argument('cast'); ap.add_argument('--vm', required=True); ap.add_argument('--out', required=True)
ap.add_argument('--title', default='demo'); ap.add_argument('--font-size', type=int, default=13)
ap.add_argument('--light', action='store_true')
a = ap.parse_args()
vm = pathlib.Path(__file__).resolve().parent / 'vm'
out = pathlib.Path(a.out)
if out.exists() and not (out / 'index.json').exists(): sys.exit(f'{out} exists and holds no frames: pick another --out')
head = json.loads(open(a.cast).readline())
tmp = pathlib.Path(tempfile.mkdtemp(prefix='rtv-'))

def run(*c, **k): return subprocess.run(c, text=True, **k)
def ex(cmd, limit): return run('cua', 'sb', 'exec', a.vm, '--timeout', str(limit), '--', cmd).returncode

run('swiftc', '-O', '-target', 'arm64-apple-macos15', str(vm / 'hidpi.swift'), '-o', str(tmp / 'hidpi'), check=True)
if ex('mkdir -p /tmp/rtv', 20): sys.exit(f'cannot reach VM {a.vm}: check `cua sb ls`')
for src, name in ((a.cast, 'play.cast'), (tmp / 'hidpi', 'hidpi'), (vm / 'setup.sh', 'setup.sh'), (vm / 'capture.py', 'capture.py')):
    run('cua', 'sb', 'cp', str(src), f'{a.vm}:/tmp/rtv/{name}', check=True, stdout=subprocess.DEVNULL)
code = ex(f"bash /tmp/rtv/setup.sh {head['width']} {head['height']} {a.font_size} '{a.title}' {'false' if a.light else 'true'}", 90)
if code == 3:
    shot = pathlib.Path(tempfile.gettempdir()) / 'rtv-approval.png'
    run('cua', 'sb', 'screenshot', a.vm, '-o', str(shot), stdout=subprocess.DEVNULL)
    print(f'NEEDS APPROVAL in the VM. Look at {shot}, then:\n  cua do switch {a.vm}\n  cua do screenshot   # click works in this image\'s pixels\n'
          '  cua do click X Y    # the Allow button; if it is refused: cua do key enter\n'
          'Dialogs come one after another: take a new screenshot and repeat until none is left.\nThen run this command again.')
    sys.exit(3)
if code: sys.exit(f'VM setup failed (exit {code})')
print('capturing, about 0.4 s per changed frame', flush=True)
if ex('python3 /tmp/rtv/capture.py', 0): sys.exit('capture failed')
run('cua', 'sb', 'cp', f'{a.vm}:/tmp/rtv/frames.tar', str(tmp / 'frames.tar'), check=True, stdout=subprocess.DEVNULL)
run('tar', 'xf', str(tmp / 'frames.tar'), '-C', str(tmp), check=True)
if out.exists(): shutil.rmtree(out)
shutil.move(str(tmp / 'frames'), str(out)); shutil.rmtree(tmp)
print(f"{out}: {len(json.load(open(out / 'index.json'))['shots'])} shots")
