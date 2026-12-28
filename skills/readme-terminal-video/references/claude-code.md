# Claude Code in the demo

`assets/xdg/fish/config.fish` defines `claude`, so the story types only `claude`. It starts without the user's CLAUDE.md, memory, plugins and MCP servers, hides mail address and organization (`IS_DEMO=1`), and allows only Read, Write and Edit. Check the flags against `claude --help` when it fails to start.

- **Plan name.** `IS_DEMO` does not hide it. The start banner shows, for example, `Claude Max`. Pass it to `prep.py --blank`.
- **Trust question.** A new demo folder asks "Trust this folder?" once and shows the full path. `story-example.py` answers it, but `prep.py` then refuses that take. Record twice: remove what the first take made, and use the second.
- **Not `--safe-mode`.** It prints a warning block at the top of the session.
- **Bash tool off.** Its output shows full paths under `/Users/<name>`. If the demo must run commands, add `Bash` to `--tools` and expect more to blank.
- **Short prompts.** Ask for one small file, then one small change, so the second answer shows as a live edit in the editor pane.
- **When is it done?** Wait until `esc to interrupt` is gone: `wait('esc to interrupt', LEFT, gone=True)`. Pump 3 s first, so the text has time to appear.
- **Speed.** `--speed 'ask 1:written 1:0.55'` between marks shortens thinking and leaves typing alone.
- Each take gives different code. Read `snap()` output before you go on, and record again if the answer is long or odd.
