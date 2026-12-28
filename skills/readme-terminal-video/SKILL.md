---
name: readme-terminal-video
description: |
  Records a short GIF or MP4 of a terminal app in the real macOS Terminal.app, for a README or a pull request. Types a scripted story into a hidden shell, removes private text, replays it in a disposable macOS VM and shoots the window there, so the user's screen, OBS and logins stay untouched.
  Use when: the user wants a demo GIF or video of a CLI, TUI, shell or Claude Code session, or wants to redo one.
  Keywords: README GIF, terminal recording, demo video, asciinema, Terminal.app, ターミナル動画, READMEに載せるGIF, デモ動画, CLIの録画.
---

# README Terminal Video

`S=~/.claude/skills/readme-terminal-video/scripts`. Set it in every command block. Each script prints its options with `--help`. Needs `uv`, `fish`, `cua`, `swiftc`, `ffmpeg` and `gifsicle`.

Four steps: `record.py` (your Mac, hidden) → `prep.py` (cut waits, remove private text) → `shoot.py` (Terminal.app in a VM) → `encode.py` (GIF or MP4). A retake of the look needs only the last two.

## Safety

- The result is public. Look at every contact sheet for old commands, paths, names, plan names and mail addresses before you hand it over or commit it.
- Logins stay on the user's Mac. Never copy credentials or `~/.claude` into the VM; it only replays recorded text.
- Create your own VM. Never use, stop or delete one that `cua sb ls` already showed. Approve permission dialogs only inside the VM you created.

## GIF or MP4

| Where it goes | Use |
|---|---|
| README | GIF, committed to the repo. It plays everywhere, also on npm. |
| README, long or needs controls | MP4 as a GitHub attachment URL alone on its own line. An MP4 committed to the repo does not play in a README. |
| Pull request | Either, with `gh pr edit <n> --attach <file>`. |

GitHub takes attachments up to 10 MB. A 33 s GIF at 1200 px is about 1 MB.

## 1. Plan the story

- Pick 3 to 5 moments that show why the app is useful, about 35 s in total. The first seconds must show how to start it.
- Make a demo folder with a short path, like `~/todo`. If it exists, pick another name.
- Copy `$S/../assets/story-example.py` and edit it. `record.py --help` lists the helpers. Wait for text on screen, not for a number of seconds.
- Claude Code in the demo → read `references/claude-code.md`.

## 2. Record

```bash
uv run --script $S/record.py story.py take.cast --cwd ~/todo
```

It uses the fish and Neovim settings in `assets/xdg`, not the user's. When the user's own look matters, copy that folder, edit it and pass `--xdg`. Keep `fish_history ''` and `fish_autosuggestion_enabled 0`: without them fish shows the user's old commands while you type.

## 3. Shorten and redact

```bash
uv run --script $S/prep.py take.cast play.cast --start start --speed 'ask 1:written 1:0.55' --blank 'Claude Max'
```

It stops when the user name, the host name or a `--forbid` text is on any screen. It cannot know other private text, such as old commands or a plan name: look for that yourself. Fix the story first; use `--blank` for text you cannot avoid, and say so in your report.

## 4. Shoot

```bash
cua sb ls; cua do status                    # note the user's VMs and current target
cua sb create macos --name <repo>-demo-gif  # about 40 s
python3 $S/shoot.py play.cast --vm <repo>-demo-gif --out frames --title todo
```

Run `shoot.py` in the background: it takes 1 to 2 minutes. On a new VM it exits 3 and prints how to approve the dialogs.

## 5. Encode and check

```bash
python3 $S/encode.py frames demo.gif   # or demo.mp4
```

Open the `.sheet.png` it writes. Then look at single frames of each moment where someone types: `ffmpeg -i demo.gif -vf "select='between(t,2,4)',tile=1x8" -frames:v 1 typing.png`.

## 6. Hand over and clean up

- README: put the GIF in the repo's asset folder and give it alt text that says what happens. Check the rendered page on GitHub.
- Tell the user what is not plain reality: shortened waits, blanked text, and settings a viewer needs to get the same result (the Neovim auto reload is one).
- Delete the VM (`cua sb rm <name> --force`), the demo folder and `frames/`. Set the old target again with `cua do switch`. Keep the story and `play.cast` until the user is happy.
