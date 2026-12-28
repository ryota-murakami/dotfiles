#!/usr/bin/env python3
"""Turn a frames folder into OUT.gif or OUT.mp4, and write OUT.sheet.png with 8 moments to look at.

Usage: encode.py FRAMES_DIR OUT.gif|OUT.mp4 [--width 1200] [--colors 256] [--hold 3]
"""
import argparse, json, os, pathlib, subprocess, sys, tempfile
ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
ap.add_argument('frames'); ap.add_argument('out'); ap.add_argument('--width', type=int, default=1200)
ap.add_argument('--colors', type=int, default=256); ap.add_argument('--hold', type=float, default=3, help='seconds on the last frame')
a = ap.parse_args()
kind = pathlib.Path(a.out).suffix
if kind not in ('.gif', '.mp4'): sys.exit('OUT must end in .gif or .mp4')
frames = pathlib.Path(a.frames).resolve(); ix = json.load(open(frames / 'index.json')); s, fps = ix['shots'], ix['fps']
secs = [(b - c) / fps for c, b in zip(s, s[1:])] + [a.hold]
with tempfile.TemporaryDirectory() as t:
    with open(f'{t}/list', 'w') as f:
        f.writelines(f"file '{frames}/{n:05d}.png'\nduration {d:.4f}\n" for n, d in zip(s, secs))
        f.write(f"file '{frames}/{s[-1]:05d}.png'\n")
    ff = ['ffmpeg', '-y', '-v', 'error', '-f', 'concat', '-safe', '0', '-i', f'{t}/list']
    scale = f'scale={a.width}:-2:flags=lanczos'
    if kind == '.gif':
        # One palette and no dither: flat terminal colors stay flat, and gifsicle can drop what did not change.
        vf = (f'{scale},split[a][b];[a]palettegen=max_colors={a.colors}:reserve_transparent=1[p];[b][p]paletteuse=dither=none:diff_mode=rectangle')
        subprocess.run([*ff, '-filter_complex', vf, '-fps_mode', 'vfr', '-loop', '0', f'{t}/raw.gif'], check=True)
        subprocess.run(['gifsicle', '-O3', f'{t}/raw.gif', '-o', a.out], check=True)
    else:
        subprocess.run([*ff, '-vf', f'{scale},fps=30,format=yuv420p', '-c:v', 'libx264', '-crf', '18', '-preset', 'slow',
                        '-movflags', '+faststart', '-t', str(sum(secs)), a.out], check=True)
sheet = f'{a.out}.sheet.png'
subprocess.run(['ffmpeg', '-y', '-v', 'error', '-i', a.out, '-vf', f'fps={8 / sum(secs):.4f},scale=900:-2,tile=2x4', '-frames:v', '1', sheet], check=True)
mb = os.path.getsize(a.out) / 1e6
print(f'{a.out}: {sum(secs):.1f} s, {mb:.2f} MB\n{sheet}: look at this before you use the file')
if mb > 10: print('over 10 MB, GitHub refuses it as an attachment: lower --width or --colors, or shorten the story')
