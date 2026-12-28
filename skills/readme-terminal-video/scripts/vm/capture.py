"""Runs inside the VM: writes the cast to the Terminal window's tty and shoots the window whenever it changes.

cua-spacesd starts it, because that process holds the Screen Recording permission and Terminal does not.
Timing comes from the cast, so a slow shot never drops or delays a frame of the result.
"""
import json, os, pathlib, shutil, subprocess, time
FPS = 12
os.chdir('/tmp/rtv'); shutil.rmtree('frames', ignore_errors=True); os.mkdir('frames')
wid, tty = open('win').read().split()
ev = [json.loads(l) for l in open('play.cast').read().splitlines()[1:]]
fd = os.open(tty, os.O_WRONLY | os.O_NOCTTY)
def put(b):
    while b: b = b[os.write(fd, b):]
put(b'\x1b[?1049l\x1b[0m\x1b[2J\x1b[3J\x1b[H')
i, shots = 0, []
for f in range(int(ev[-1][0] * FPS) + 2):
    buf = b''
    while i < len(ev) and ev[i][0] <= f / FPS: buf += ev[i][2].encode(); i += 1
    if not (buf or f == 0): continue
    put(buf); time.sleep(0.06)
    png = f'frames/{f:05d}.png'
    subprocess.run(['screencapture', '-x', '-o', f'-l{wid}', png])
    if not pathlib.Path(png).exists(): raise SystemExit(f'no shot at frame {f}: window {wid} is gone or permission was taken away')
    shots.append(f)
json.dump({'fps': FPS, 'shots': shots}, open('frames/index.json', 'w'))
subprocess.run(['tar', 'cf', 'frames.tar', 'frames'], check=True)
