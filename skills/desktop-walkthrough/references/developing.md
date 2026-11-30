# Developing the skill

How to change the HUD, the session bridge or `dw`, and try the change without disturbing the walkthrough on screen. `README.md` says where the source lives and how the install is linked.

## What the HUD is for

The owner's goal (said on 2026-11-20): an agent that feels native to macOS. A harness today is used inside its own app (the chat, a built-in browser, built-in tools), and work outside it (computer use) means leaving the chat session. If the OS itself wrapped the harness there would be nothing to leave. The HUD is that wrapper: the agent's status, the conversation and its message box, its questions and its explanations are over whatever app is in front.

Judge a change by that. The HUD is with the user all day, over any app, like a part of the system: it follows the platform's conventions, and each thing that still sends the user back to the chat is a gap to close.

## Where things are

| Path | Holds |
| --- | --- |
| `scripts/dw` | the helper: every command the agent runs. One function per command, dispatched at the bottom |
| `hud/HUD.swift` | the HUD class: stored views, launch, timers, settings, stop, lifecycle, and the paths of the state files |
| `hud/Bar.swift` | the status bar, its click-through, and the session state (`currentActivity`) |
| `hud/Border.swift`, `hud/BorderGlow.swift` | the glowing blue border around the screen while the walkthrough acts, and its fade: a click-through window per screen that stretches one small image; the line's width, the image's pixels and the fade's steps are plain functions |
| `hud/ActingLabel.swift`, `hud/ActingRules.swift` | the acting label (`Claude using Mac` on its plate beside the stop button) and the rules of the acting UI as plain functions: the label's timing, when the border and the label show, what VoiceOver hears, the widths at the end of the bar |
| `hud-tests/`, `scripts/hud-unit`, `scripts/hud-acting-check` | the checks of the acting UI (see "Checks for the acting UI" below): `support/` what both share, `unit/` the plain functions and the label drawn off screen, `acting/` the real HUD made to act |
| `hud/Explainer.swift`, `explainer/page.html` | the explainer panel and the template of a page; the reading panel shared with the note, and Command-C for a selection in either (`PageSelection`) |
| `hud/Note.swift`, `explainer/note.html` | the note popup and the template of a note |
| `hud/Reading.swift` | reading feedback: the progress kept in `progress.json`, the achievements, what a mark, an understood note and 次へ lead to |
| `hud/Sound.swift`, `sounds/synth.py` | playing the sound effects; their source (rendered to `<state>/sounds` by `dw` before it starts the HUD) |
| `hud/Effects.swift`, `explainer/effects.html` | the effects layer: a see-through window over the screen and the page that draws in it (banner, achievement, sparks, ring) |
| `hud/AskPrompt.swift` | the prompt card: answers, feedback buttons, parking, stepping behind the explainer, staying on the desktop of its page |
| `hud/Pending.swift` | the delivery progress of a press |
| `hud/KeyCast.swift` | the key display: the keys `dw press` and `dw keycast` report (one line each in the state file `keycast`), drawn large at the bottom-left corner; from a combination to its glyphs |
| `hud/Mirror.swift` | the mirror's panel (header, zoom, the earlier plain feed and its message box); the shared edge resize handle |
| `hud/MirrorPage.swift` | the web view of the mirror's page: handing it the bridge's two documents, taking its messages |
| `packages/mirror` | the mirror's page (React, built into `dist/index.html`): `src/rows` one component per kind of row, `src/live` the spinner line, input box and footer, `src/terminal` the cell layout and the theme, `src/gallery` every row and state from sample data |
| `packages/protocol` | the documents the bridge writes (`mirror-transcript.json`, `mirror-live.json`) and the messages the page posts, as zod schemas; sample data for specs and the gallery |
| `packages/handout` | `dw handout`: `src/contract.ts` the shapes dw, the renderer, the builder and page.html meet in (zod schemas, the HANDOUT_* codes); `src/builder` the builder (one file, `dist/builder.html`); `src/controller` the script and CSS inside every Handout |
| `handout/main.swift` | the Handout renderer: three web views in a concealed window (builder, page, verify), the time limits, a look at dw's process right before publishing, publishing by exclusive create or `renamex_np` swap (a non-Handout found there is left before anything is written). `--hud` renders pages the way the HUD does, for the HUD golden |
| `fixtures/hud-golden`, `scripts/hud-golden`, `scripts/handout-check` | the HUD regression baseline and the renderer-level cases of `dw handout` (run by `scripts/check` in a logged-in macOS session) |
| `scripts/dw-check` | dw's plumbing case by case, without the HUD or WebKit: narration, `dw front`, records, resume, audience markers and what `dw handout` checks before its renderer starts (dw's functions under a scratch state, with agent-desktop, the HUD and the renderer replaced by stand-ins; `scripts/check` runs it on macOS). Its last cases run copies of `scripts/check`, `scripts/hud-unit` and `scripts/hud-acting-check` from outside: a mistyped option (exit 2), `-h`, a build that fails (S2) and a test that fails (exit 1); and they build the acting check's program to see it refuse a folder without this run's marker and a folder a live HUD uses (S3) |
| `hooks/mirror.ts`, `hooks/mirror.test.ts` | what the bridge reports for the mirror: it watches the terminal's drawing events and keeps the rows in the terminal's order |
| `docs/claude-code-tui/` | how Claude Code draws its terminal UI: the rules the page follows, with where each was read |
| `hud/Settings.swift`, `hud/SettingsCard.swift` | the options (add one line to the registry to add a setting; a slider shows a percentage unless its line names a `unit`) and the card that shows them |
| `hud/Controls.swift` | shared controls: buttons, the state badge, tooltip-style placement (`popupFrame`), cursors, hot keys (`HotKey`), a shortcut of modifier keys alone (`ModifierChord`), a shortcut the user records (`Shortcut`, `ShortcutRecorder`), and the switch that hides every surface (`hudHidden`, applied by `NSWindow.setConcealed`) |
| `hud/Appearance.swift` | the look every surface shares: the dark appearance, each surface's colour, the material behind translucent surfaces, the accessibility display settings |
| `hooks/register.ts`, `hooks/register.test.ts` | the session bridge (the plugin's hooks module) and its tests |
| `package.json`, `turbo.json`, `.github/workflows/desktop-walkthrough.yml` (repository root) | the workspace's tasks and the CI that runs them on every push and pull request touching the skill |

Everything the three parts say to each other goes through small files in the state folder. A new signal is a new file: name its path in `hud/HUD.swift` (or the surface's own file) with who writes it and what it means, and list it in the header of `hooks/register.ts` when the bridge reads or writes it.

## The loop

1. Edit the source.
2. `scripts/check` (bash syntax and pitfalls, shellcheck, Swift typecheck, the HUD's unit tests, plugin validation, hooks tests). After a change under `hud/`: `scripts/check --screen`, which also makes a scratch HUD act and reads it (a second status bar and the screen border show for about 20 s).
3. Try a changed HUD on a **scratch instance**, never on the one the user is watching:
   - build: `swiftc -O -swift-version 5 hud/*.swift -o <tmp>/StatusHUD`
   - give it a state folder of its own and start it: `<tmp>/StatusHUD <tmp state folder>`
   - drive it: `DW_HOME=<tmp state folder> scripts/dw …` (create `<tmp state folder>/bridge/owner` so that `dw` treats a walkthrough as active)
   - stand in for the session by writing the files it would write (`bridge/state.json`, `bridge/tool-class`, `status.txt`, …)
   - quit it: `touch <tmp state folder>/quit`
4. Compare what is on screen with what was meant: `screencapture -x -R x,y,w,h file.png` for a still, and for anything that moves or changes over time `screencapture -V <seconds> out.mov`, then frames with `ffmpeg -i out.mov -vf fps=5 frame_%03d.png`.
5. Put the new build in front of the user: `dw note --clear` (a note still on file is shown again at launch, on whichever desktop is active), `touch <state>/quit`, wait for the HUD to exit, then any `dw say`: it rebuilds and relaunches, with the explainer and the mirror open or closed as the user left them. A HUD the user quit from its settings is not relaunched (`hud-closed-by-user`): leave it closed and say so.
6. A change to `explainer/page.html` reaches pages already shown with `dw explain --rebuild` (every page is built again from its Markdown); `explainer/effects.html` and `sounds/synth.py` are taken up when `dw` next starts the HUD.
7. A change under `hooks/` or `.claude-plugin/` reaches the running session only after the user runs `/reload-plugins`. Make the HUD work with the bridge that is loaded until then (a missing file means "not known", never "no").
8. A change to the mirror's page (`packages/mirror`, `packages/protocol`): `pnpm install` once, then
   - look at it in the gallery: `pnpm --filter @dw/mirror dev`, open `/gallery.html` (every row and state from sample data, at two widths, with a clock you can drive);
   - `pnpm check` (lint, format, types, specs, build). The build writes `packages/mirror/dist/index.html`: commit it with the source, CI fails when the two differ;
   - `dw` copies the built page to `<state>/mirror/index.html` when it starts the HUD; on a scratch HUD copy it there yourself and evaluate `location.reload()` in the page.
9. Compare the mirror with the real terminal, the same moment on both sides: take the terminal's screen as text with its colours (a multiplexer's pane read, read-only), copy the bridge's two documents, feed them to the built page in a headless browser at the terminal's width, and compare the texts word by word. Record both for a few minutes while a session works to see rows appear, fold and change. The terminal's screen shows a private conversation: keep the captures out of the repository, and build sample data by hand.
10. A change to `dw handout` (`packages/handout`, `handout/main.swift`, page.html's Handout mode, `explain_build`): `pnpm --filter @dw/handout test` for the builder and the controller, `pnpm build` and commit `packages/handout/dist` with the source (`scripts/check` fails when the two differ), then `scripts/handout-check`, which exports synthetic Records through the real renderer under a scratch state folder and compares the HUD's rendering with `fixtures/hud-golden`. A change to the HUD's own rendering that is meant: `scripts/hud-golden capture` (it writes nothing unless every fixture page builds; `DW_GOLDEN_DIR` captures into a copy instead), and look at the difference before committing it. A change to `dw front`, dw's records, markers or the checks before the renderer: `scripts/dw-check`, which runs in about a minute.
11. Try a changed bridge without touching the installed plugin: copy `hooks/` and `packages/protocol/src/index.ts` into a dev mod (the plugin-authoring skill says where), with the state folder in `paths()` pointed at a scratch folder, and run a scratch HUD on that folder. A dev mod loads when the turn that wrote it ends, so every trial of a bridge change needs a turn to end; remove the dev mod afterwards.

## Checks for the acting UI

The screen border and the acting label (`Claude using Mac`) show only while a walkthrough acts. Two scripts check them without one.

| Command | Checks | Needs | Takes |
| --- | --- | --- | --- |
| `scripts/hud-unit` | the rules as plain functions (the U tests) and the label drawn off screen (the V tests) | `swiftc` | about 10 s |
| `scripts/hud-acting-check` | the real HUD on a scratch state folder, made to act: what its own objects say (the W assertions) and what its own windows show (the R assertions) | a logged-in macOS session; for R, Screen Recording allowed for the terminal | about 40 s, of which a second status bar and the screen border show for about 20 s |
| `scripts/hud-acting-check --no-screen` | the same without R | a logged-in macOS session | about 35 s |

While editing the acting UI run `scripts/hud-unit`, then `scripts/hud-acting-check`. Before a commit run `scripts/check --screen`, which runs both with everything else. CI (the job `hud`) runs `scripts/hud-unit`, type-checks the acting check's sources and runs `scripts/hud-acting-check --no-screen` as its last step; when that step fails, the next one prints the `acting.log` of the kept folder.

- **Where a rule goes.** A rule (when something shows, a number, a colour, a width) is a plain function in `hud/ActingRules.swift` or `hud/BorderGlow.swift`, which import Foundation only, with a test in `hud-tests/unit/` that is named by what the user sees and compares with hard-coded values. The views ask the functions and hold no rule of their own.
- **A render test** (V) draws `ActingLabel` off screen at scale 2 with a clock the test sets (`hud-tests/unit/ActingLabelRenderTests.swift`): make the label, set its clock, draw, and compare the five zones of the text. Glyph edges differ between macOS versions; zones and counts do not.
- **The acting check holds the HUD's clock and its voice.** `hud-tests/acting/main.swift` starts the real HUD with `startHUD()`, replaces `actingClock` and `speak`, and drives the HUD through the files a session writes. A fade or a rhythm is never timed on the real clock: the check moves its clock by an exact amount, the HUD's own fast timer takes the step, the view's own draw path draws it, and the result is compared exactly. A new assertion about time follows that pattern; on the real clock assert only that a state is reached (`reach`).
- **It cannot touch the HUD the user is watching.** Its state folder is a scratch one made for that run (the program refuses any other), it registers no system-wide shortcut, it says nothing to VoiceOver, and the script becomes the program, so ending the script's process ends the scratch HUD.

A line reads `  ✓ <id> <name>` (passed), `  ✗ <id> <name>: <found>, expected <what>` (failed, with both values) or `  - <id> <name> (not checked)`. The last line starts with the script's name and gives the counts and the time taken, or the reason when the run is not checked (N0, N1); the counts are then on the line before it. Exit status: 0 passed, 1 failed, 2 an unknown argument (named on standard error before the usage text), 3 not checked and nothing failed, which is never a pass.

| Id | What | When it fails or is not checked |
| --- | --- | --- |
| U | the plain functions | a rule or its number changed: change the function and its test together, on purpose, or put the constant back |
| V | the label as drawn off screen | the drawing no longer follows the rules |
| S1 | `swiftc` is installed (printed only when it fails) | `xcode-select --install` |
| S2 | the check builds (printed only when it fails) | the compiler's errors follow the line |
| S3 | the state folder is the one the script made for this run, no HUD lives in it, and its settings keep the scratch HUD off the keyboard | run the script, never the program inside a kept folder |
| S4 | the scratch HUD drew its bar within 10 s, holds no system-wide shortcut and runs on the system's clock | read `acting.log` in the kept folder |
| W | the running HUD's own objects | the line carries the value found and the value expected |
| R | captures of the HUD's own windows, by window number | open the PNGs in the kept folder |
| N0 | not checked: no screen session (as over ssh) | run it in a logged-in macOS session |
| N1 | not checked: the window server gives the check's process no captures | allow Screen Recording for the terminal (System Settings, Privacy & Security, Screen & System Audio Recording), and run it again. A capture was also refused once for a moment and allowed a minute later: run it again before changing a setting. What a locked screen gives was not tried: a capture that fails while the permission stands is a failed R0, not N1 |

A run that fails after its build, or is not checked, keeps its scratch folder and prints `hud-acting-check: kept <path>` on the line before the counts: the captures, `acting.log` (what the HUD wrote to standard error, Auto Layout complaints included) and `build.log`. A build that fails (S2) prints the compiler's errors instead and leaves no folder. `--keep` keeps the folder after a pass too. The display settings (Reduce motion, Reduce transparency, Increase contrast) do not stop the check: it reads them first and expects the form each selects.

## Things that bit

- A row of the terminal is not one id from start to end. A tool call is drawn as a row of its own while its input arrives and joins a folded run after; a folded run is drawn under one id while the response streams and under another once it is whole; after a compaction the kept messages are drawn again under their own ids. Each case is handled in `hooks/mirror.ts` and has a test: a new one shows as a row that appears twice or never goes away.
- The drawing events carry a row's data, not everything its line shows: a folded run's thinking time, the count after "still running", the permission mode. The bridge works those out from other events (`turn.step` chunks, the hint line, the classic hooks' input), each next to where it is used.
- A hooks module has no timers of its own and a hook has ten seconds: the `tool.call` hook that holds GUI commands while the user types is cut off after that and the command runs.
- A scroll container reports the page's own scrolls with the same event as the reader's, a frame late: a pin that follows new rows must not take its own echo for the reader scrolling away (`createPin`).
- The page is told nothing when its panel hides: after a reload it says `ready` again and the HUD forgets the focus and the draft the earlier page reported.
- What the terminal words itself and a plugin cannot read is left out, never worded by us (the agents under the footer, the user's status line): a line the user has never seen in their terminal does not belong in the mirror.

- A layer's `contents` set by hand belongs on a layer the view hosts (`view.layer = CALayer()` before `wantsLayer`): AppKit may replace the contents of a layer it manages. The screen border does this, and sets `contentsScale` itself, which AppKit does only for layers it manages.
- A fade stepped by a timer starts at 0, where a fade out ends too. The border's windows left the screen at the first step of their fade in until the step asked for the target as well; it showed only when the acting check held the clock still.
- The HUD removes a `typing` file it did not write (`updateTypingFlag`, every 0.2 s): a check makes the HUD type by putting a draft into `hud.input`. A setting written into `settings.json` never reaches a running HUD: change it through `settings.set`.
- The live HUD and a scratch HUD are both called `StatusHUD`: accessibility queries by app name reach the live one. Click the scratch one by coordinates read from a screenshot.
- The bar ignores the pointer until it rests on a control: `mouse-move`, wait half a second, then click.
- A web view in a panel that is not on screen can report a size it will not keep: measure again once the panel shows.
- Cursor rects do nothing in a panel that is never key: set cursors from an always-active tracking area (`HoverCursorView`). The window server also ignores `NSCursor.set()` from an app that is not active, which the HUD almost never is: `allowCursorInBackground` lifts that at launch.
- A cursor is checked with another app active, as in a walkthrough. The HUD's own `NSCursor.current` changes even when the screen keeps the arrow: read `NSCursor.currentSystem` from a throwaway tool that moves the pointer with posted mouse-moved events, and capture with `screencapture -C`. The pointer is the user's: move it only when `CGEventSource.secondsSinceLastEventType` says their hands are off, and put it back.
- A page template is tried in a browser before the HUD: build it with test data in place of `<!--DW_DATA-->`, serve it over http beside a copy of `<state>/explain/vendor` (the page's own policy allows `file:` only: widen it to `'self'` in the copy), and define `window.webkit.messageHandlers.dw.postMessage` before the page loads to collect what it reports. Headless, nothing shows on the user's screen, and what the page sends the HUD is the result. `effects.html` is tried the same way by calling `fx.banner(…)`.
- To look at a scratch surface, capture its window, never a region of the screen: `screencapture -x -o -l <window number>` (a test-only file writes the surfaces' `windowNumber` to a state file). A region shows whatever is there now, and that was the user's chat app twice: they had brought their window over the scratch panel, and later moved to another desktop. The effects layer captured by its window is the effect on a clear background.
- A scratch HUD is driven without the pointer: a test-only file evaluates script in the web views (`document.querySelector('#rd-go').click()`), calls `hud.answerAsk("ok")`, and logs every sound and effect. A scratch `settings.json` with a low `feedback.volume` and `mirror.visible` 0 keeps it quiet and small.
- A shadow set on the layer of a view (`layer.shadowOpacity`) is not drawn: AppKit owns that layer and takes the shadow from the view (`view.shadow = NSShadow()`); the layer's `shadowOpacity` can then be animated. Found when the glow of the main answer never showed.
- The stop button and Control-Option-Command-Period abort the agent's own turn: press them only on a scratch HUD.
- A keyboard shortcut reaches the HUD only as a Carbon hot key (`HotKey`), and a registered hot key is taken from every other app, the live HUD included: the stop shortcut pressed for a scratch HUD stops the live one too. Register one only while it means something (Command-C: `HUD.updateCopyHotKey`), and test it on a scratch HUD with a posted key event (`CGEvent`, `.cghidEventTap`) after a test-only file confirmed that it is registered: an unregistered key would land in the user's app.
- A posted key event for a function key triggers a hot key only with the function flag among its flags (`.maskSecondaryFn`), as a real keyboard sends it. F13 to F20 with Control-Option-Command make test shortcuts no app uses: give the scratch HUD one in its `settings.json` (`hud.toggleKey` = modifiers × 1000 + key code).
- A shortcut of modifier keys alone (`ModifierChord`) is tried by posting flags-changed events to the scratch HUD's own process (`CGEvent.postToPid`, the event's type set to `.flagsChanged` and its flags to the raw value with the left/right bits, such as `0x180150` for right Option with right Command): they reach its local monitor and leave the user's keyboard alone. Posted system-wide (the only way to try the global monitor) they hold those modifiers for every app for that moment, and the user's next key becomes a shortcut: post all four changes within a few milliseconds, and only after `CGEventSource.secondsSinceLastEventType` says the keyboard is idle and `flagsState` that no modifier is down.
- Posted key presses and clicks are not counted by `CGEventSource.secondsSinceLastEventType` or `counterForEventType`: only real input is. The chord's rule "nothing else was pressed while it was held" reads them, so it cannot be tried with posted keys.
- A scratch HUD reads `explain-frame` once, at launch: write the frame before starting it. `ask-position` is read on every tick, so a card can be moved over the explainer (to try `tuckAsk`) while it runs.
- The user's own clicks close a scratch settings card (it closes on a click outside it) between two test commands: give the test-only file a whole sequence at once, and have it note the state at each point.
- The settings card takes the keyboard only while a shortcut is recorded. Try the recorder's rules by handing it key events in-process (a test-only file calls its `keyDown` with `NSEvent.keyEvent`). Post a real key only after the test-only file confirmed that the card is key and recording, and only a shortcut no app uses: a key posted while the card is not key lands in the user's app.
- A surface that hides conceals itself before it orders itself in (`setConcealed`, then `orderFrontRegardless`): the other way round, one that opens while the HUD is hidden could show for a frame.
- WebKit lays out only web views in a window that is on screen; it has no headless mode. A window ordered in with `alphaValue = 0` and `ignoresMouseEvents = true` (the HUD's way of hiding a surface) counts as on screen: its pages report `visibilityState` visible, run timers and `requestAnimationFrame`, and lay out mermaid's labels. The Handout renderer renders in such a window (probe of 2026-11-27).
- A web view loaded with `loadFileURL(_:allowingReadAccessTo:)` shows an image outside the read-access folder, but does not load a script reached through a symlink that points outside it: copy the file inside (`dw handout` copies the libraries into its scratch folder).
- WebKit may run a page's module script after it reported the load finished (`didFinish`): code that calls into such a page waits until what it calls exists (the renderer waits up to 5 s for `dwHandout`).
- A page can run script for a test without a click: Markdown passes HTML through, so `<img src="x" onerror="…">` runs when the page renders (selecting a paragraph, for the copy shortcut).
- `dw start` on a scratch folder starts a real agent-desktop session, whose cursor overlay shows on the user's screen and stays after the folder is deleted. To test `dw`'s own flow, put stand-ins first: a script named `agent-desktop` on `PATH` that logs its arguments and `AGENT_DESKTOP_SESSION`, and a script at `<scratch>/bin/StatusHUD` that writes `hud.pid` and waits for `quit`. Nothing shows on screen, and the log is the result.
- A system colour (`systemBlue`, `labelColor`) read outside of drawing can resolve for the light theme, and a layer keeps the value it was given: give layers `color.hudCG`. Text fields and symbols take the colour itself and follow the app's appearance (`hudAppearance`).
- A new translucent surface gets `makeHUDMaterial` under its tint and `surfaceAlpha` for its opacity, and an `applyLook()` that `HUD.applyDisplayOptions` calls. The three accessibility display settings (contrast, transparency, motion) are the user's system settings: their code paths have not been watched on screen yet, and switching them for a test needs the user's word.
- A click posted at a scratch panel lands on whatever window is in front at that point, and the user's app may have come over the panel since it was shown: run `dw explain --show` on the scratch HUD right before the click. Which surface is over which is read from `CGWindowListCopyWindowInfo` (on-screen windows come front to back, each with its layer: 0 ordinary, 25 status bar), before and after the click.
- A window at the ordinary level (the explainer) that is ordered out and in again returns to the desktop (Space) it was on; a `.transient` one comes to the active desktop. Every surface but the bar and the border is `.transient` (`stageCollectionBehavior`), and is moved only by `orderFrontOnActiveSpace`.
- Ordering a surface out and in to hide it for a moment moves it to whichever desktop is active when it returns: hide it with `setConcealed` (invisible and click-through, still on its desktop).
- Which desktop a window is on can be checked without switching desktops, with two private window-server calls in a throwaway Swift tool: `CGSCopySpacesForWindows(CGSMainConnectionID(), 7, [windowNumber])` lists a window's desktops for any process (window numbers from `CGWindowListCopyWindowInfo`), and `CGSMoveWindowsToManagedSpace` moves a window to another desktop, but only the calling process's own windows: build the scratch HUD from a copy of `hud/` with a file that does it on request. Have the same file write each surface's desktop and flags to a state file, and call a button's action on request (`hud.showAsk()`): a test of the desktops then needs no screenshot, no click and no desktop switch.
