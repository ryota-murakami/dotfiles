#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.11"
# dependencies = ["pyte==0.8.2"]
# ///
"""Run a story against a real shell in a hidden pty and save it as an asciicast v2 file.

Usage: uv run --script record.py STORY.py OUT.cast --cwd DEMO_DIR [--cols 112] [--rows 30] [--env K=V]

A story is plain Python that calls these helpers:
  wait(regex, cols=None, timeout=120, gone=False)  wait until the screen shows (or stops showing) regex;
                                                   cols=(from, to) looks at one pane only
  typ(text)  type like a person      enter()  press Return      key('C-g', 'Right')  press keys
  pump(sec)  let the app run         mark(name)  name this moment for prep.py
  snap(name) print the screen        cwd  the demo folder as a Path
"""
import argparse, codecs, fcntl, json, os, pathlib, pty, random, re, select, shutil, struct, sys, tempfile, termios, time
import pyte

ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
ap.add_argument('story'); ap.add_argument('out')
ap.add_argument('--cwd', required=True, help='demo folder; its path shows in the prompt, so keep it short, like ~/todo')
ap.add_argument('--cols', type=int, default=112); ap.add_argument('--rows', type=int, default=30)
ap.add_argument('--shell', default='fish')
ap.add_argument('--xdg', default=str(pathlib.Path(__file__).resolve().parent.parent / 'assets/xdg'),
                help='config template (fish, nvim); a copy is used, never your own config')
ap.add_argument('--env', action='append', default=[], metavar='K=V')
a = ap.parse_args()

cwd = pathlib.Path(a.cwd).expanduser().resolve()
if not cwd.is_dir(): sys.exit(f'--cwd {cwd} does not exist: create the demo folder first')
shell = shutil.which(a.shell) or sys.exit(f'{a.shell} is not on PATH: install it or pass --shell')
tmp = tempfile.mkdtemp(prefix='rtv-'); shutil.copytree(a.xdg, f'{tmp}/xdg')
# A clean env: the parent's tokens and agent variables must not reach the demo.
env = {k: os.environ[k] for k in ('HOME', 'USER', 'LOGNAME', 'PATH') if k in os.environ} | {
    'SHELL': shell, 'TERM': 'xterm-256color', 'COLORTERM': 'truecolor', 'TERM_PROGRAM': 'Apple_Terminal',
    'LANG': 'en_US.UTF-8', 'XDG_CONFIG_HOME': f'{tmp}/xdg', 'XDG_DATA_HOME': f'{tmp}/data',
    'XDG_STATE_HOME': f'{tmp}/state', 'XDG_CACHE_HOME': f'{tmp}/cache',
} | dict(kv.split('=', 1) for kv in a.env)

pid, fd = pty.fork()
if pid == 0:
    os.chdir(cwd)
    os.execve(shell, [os.path.basename(shell)], env)
fcntl.ioctl(fd, termios.TIOCSWINSZ, struct.pack('HHHH', a.rows, a.cols, 0, 0))
screen = pyte.Screen(a.cols, a.rows); stream = pyte.ByteStream(screen)
dec = codecs.getincrementaldecoder('utf-8')('replace')
events, marks, t0 = [], [], time.time()

def save():
    with open(a.out, 'w') as f:
        f.write(json.dumps({'version': 2, 'width': a.cols, 'height': a.rows}) + '\n')
        f.writelines(json.dumps(e) + '\n' for e in events)
    json.dump(marks, open(a.out + '.marks', 'w'))
def text(cols=None):
    lo, hi = cols or (0, a.cols)
    return '\n'.join(r[lo:hi] for r in screen.display)
def fail(why): print(text()); save(); sys.exit(why)
def pump(sec):
    end = time.time() + sec
    while (left := end - time.time()) > 0:
        if not select.select([fd], [], [], left)[0]: continue
        try: data = os.read(fd, 65536)
        except OSError: data = b''
        if not data: fail('the shell exited before the story ended')
        events.append([round(time.time() - t0, 4), 'o', dec.decode(data)])
        # Answer the device query fish waits for, as Terminal.app would.
        if re.search(rb'\x1b\[0?c', data): os.write(fd, b'\x1b[?1;2c')
        try: stream.feed(data)
        except Exception: pass  # pyte lacks some sequences; the cast keeps the raw bytes
def wait(pat, cols=None, timeout=120, gone=False):
    end = time.time() + timeout
    while bool(re.search(pat, text(cols))) == gone:
        if time.time() > end: fail(f'timeout: {"still shows" if gone else "never showed"} {pat!r} (screen above)')
        pump(0.1)
KEYS = {'Enter': '\r', 'Esc': '\x1b', 'Tab': '\t', 'Up': '\x1b[A', 'Down': '\x1b[B', 'Right': '\x1b[C', 'Left': '\x1b[D'}
def key(*names, gap=0.8):
    for n in names:
        s = chr(ord(n[2].upper()) - 64) if re.fullmatch(r'C-[a-zA-Z]', n) else KEYS.get(n)
        if s is None: fail(f'unknown key {n!r}: use C-<letter> or {", ".join(KEYS)}')
        os.write(fd, s.encode()); pump(gap)
def enter(): os.write(fd, b'\r')
def typ(s):
    for c in s: os.write(fd, c.encode()); pump(random.uniform(0.035, 0.085))
def mark(name): marks.append([round(time.time() - t0, 3), name]); print(marks[-1], flush=True)
def snap(name): print(f'--- {name}\n{text()}', flush=True)

random.seed(7)
exec(compile(open(a.story).read(), a.story, 'exec'))
save(); os.close(fd); shutil.rmtree(tmp, ignore_errors=True)
print(f'{a.out}: {events[-1][0]:.1f} s, {len(events)} events')
