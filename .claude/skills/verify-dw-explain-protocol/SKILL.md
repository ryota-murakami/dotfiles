---
name: verify-dw-explain-protocol
description: Model-checks (TLA+) how `dw explain` in skills/desktop-walkthrough numbers, publishes and confirms explainer pages while other dw explain calls, a `dw explain --clear` and the HUD's explainer panel run at the same time. Use when a change touches cmd_explain, explain_build, record_page, record_clear, hold_lock or release_lock in scripts/dw, the `rendered` report in explainer/page.html, or the "rendered" case of hud/Explainer.swift, or when someone asks whether parallel dw explain calls can collide or lose a page.
---

# Verify the dw explain protocol

`dw explain` writes a numbered page into the explainer panel and into the running record, then waits until the panel says it rendered that page. Several dw explain calls can run at once (an agent sends two pages back to back, or a `--clear` lands mid-page), and the HUD renders pages on its own schedule. Tests run one order of these steps. This check tries every order of the steps of a small model, `DwExplain.tla`, with the TLC model checker.

TLA+ fits because the question is about the order of steps across processes, not about one function's inputs.

## What it checks

| Property | In one sentence | Harm when broken | Now |
|---|---|---|---|
| `NoNumberCollision` | A new page never takes a number the panel already lists. | Two pages share a number: one overwrites the other in the panel and in the record. | holds |
| `RecordMatchesPanel` | Whenever no dw explain holds lock 7, the record holds exactly the pages the panel lists. | The Handout built from the record misses pages the reader saw, or shows ones they did not. | holds |
| `AckSound` | dw explain says "the panel did not confirm it rendered" (exit 3) only when the panel has not reported its page by then. | A false "HUD closed?" alarm, and the page's diagram errors are never printed. | **finding F1** |
| `AckFresh` | The report dw explain takes as its page's confirmation is of the version it built. | Diagram errors are printed for another version of the page: a broken page passes as fine. | **finding F2** |

Each holding property was seen failing on a broken copy of the protocol (`Variant = "unlock-early"`: lock 7 let go right after the page number is taken). check.sh reruns those two broken copies every time, so a property that can no longer fail shows up as UNEXPECTED.

## Run it

```bash
.claude/skills/verify-dw-explain-protocol/check.sh
```

It needs Java 17 or newer (`brew install openjdk@17`). On first run it downloads the pinned tla2tools 1.7.4 into `.tools/` and checks its sha256. The run takes about 10 seconds. Each check prints one line:

- `HOLDS`: the property held in every reachable state.
- `KNOWN FINDING`: the current code breaks the property in the way recorded below.
- `CAUGHT`: the broken copy broke the property, as it must.
- `UNEXPECTED`: a check came out otherwise. Read the next section.
- `STALE`: covered code changed since the sync commit. See "When the covered code changed".

Exit 0 means everything came out as expected and nothing covered changed. Exit 1 means a check came out otherwise. Exit 2 means covered code changed, or Java or the jar is missing. TLC's full output, with any counterexample, is in `out/<check>.out` (ignored by git).

## Read the result

Read every result with the pstack `/statechart` skill. For a violation it shows the shortest path to the bad state in plain words. For a pass it draws how the system moves between states.

- **`holds` came out violated.** Turn the counterexample into steps of the code, using the model map below. If scripts/dw allows that order, it is a real bug: report it with those steps. Do not weaken the property or the model until it passes, and do not change product code unless the user asks. If one step of the trace is not one step of the code (the model let two things happen apart that the code does together, or the reverse), the model is wrong: fix the model.
- **`ack` or `ack-fresh` came out holding.** The finding may be fixed. Confirm in the code which change fixed it. Then change its expectation in check.sh to `holds` and move it to "Fixed findings".
- **A `mutant-*` check came out holding.** The property no longer catches the break it guards. The model drifted from the code, or the property became vacuous. Fix that before you trust a pass.
- **`error`.** TLC could not parse or evaluate the model. The reason is in `out/<check>.out`.

## Does my change touch it?

`coverage.tsv` lists every covered unit, its hash at the sync commit, and the sync commit itself (the `# sync` line). check.sh compares the hashes on each run and prints `STALE` for a unit that changed.

| Covered unit | What the model takes from it |
|---|---|
| scripts/dw `cmd_explain` | The page path from `hold_lock "$EXPLAIN/.dw-lock" 7` to the wait for rendered.json, and the `--clear` path |
| scripts/dw `explain_build` | index.json rewritten through jq and mv: the page is listed, `.current` is set |
| scripts/dw `record_page`, `record_clear` | The record's pages (lock 8, always taken inside lock 7 on these paths) |
| scripts/dw `hold_lock`, `release_lock` | flock on a descriptor: one holder at a time |
| explainer/page.html `type: 'rendered'` | A loaded page reports `{type: 'rendered', page: data.n}` |
| hud/Explainer.swift `case "rendered":` | Every report is written to rendered.json, over the one before |

## When the covered code changed

1. Read what changed: `git diff <sync commit> -- <the STALE files>`, looking at the STALE units.
2. For each change, find the model actions that describe it (model map below). Update them so that each action is again one step the code takes without another process seeing a half-done state. Keep the names of scripts/dw.
3. A new step that writes index.json, rendered.json or the record, or a step that moves in or out of the lock 7 section, needs its own action.
4. Run check.sh until every check comes out as expected, or until you have a real violation to report.
5. Only after you have confirmed that the model describes the code at HEAD, run `check.sh --record`. It writes the current hashes and HEAD's commit into coverage.tsv. Never run it only to silence STALE.

## Model map

| Action in DwExplain.tla | Code |
|---|---|
| `TakeLock`, `LockBusy` | `hold_lock "$EXPLAIN/.dw-lock" 7`, which gives up after `DW_LOCK_WAIT` ("being changed by another dw: nothing changed") |
| `Number` | `n=$(jq -r '.current // 0' ...)`, then max + 1 for a new page. `--page N` takes N or dies with "there is no page N" |
| `RmRendered` | `rm -f "$EXPLAIN/rendered.json"` before explain_build |
| `Build` | `explain_build`: pages gains N; `.current` becomes N, or the shown page for a `--page` rewrite |
| `Record` | `record_page "$n" ...` |
| `Unlock` | `release_lock 7` after record_page |
| `CodeRead` | `explain_code_held` (time passes). A `--page` rewrite of a page the reader is not on returns 0 here |
| `Confirmed`, `TimedOut` | The loop of 20 × 0.5 s on `.page` of rendered.json, then exit 0, or exit 3 with "the panel did not confirm it rendered" |
| `ClearRecord`, `ClearIndex`, `ClearRendered` | `--clear`: `record_clear`, the pages moved aside and the empty index renamed into place, then `rm -f rendered.json`, `explain_code_clear` and `release_lock 7` |
| `PanelLoads`, `PanelReports` | The panel loads any listed page; page.html posts `rendered`; Explainer.swift writes rendered.json |

`MC.tla` holds the scenario: two new pages (`a`, `b`), one `--page` rewrite (`r`, which also stands for `--replace`, since both rewrite the shown page) and one `--clear` (`z`). Each `.cfg` file is one check.

## Findings in the current code

Reported, not fixed: these are for the owner to decide. Tracked in GitHub issue #67.

**F1: a confirmation removed by another call (`AckSound`, out/ack.out).**

1. `dw explain a.md` builds page 1, lets go of lock 7, reads the code of its links, and starts waiting for rendered.json to name page 1.
2. The panel renders page 1, and Explainer.swift writes `{"page": 1, ...}` to rendered.json.
3. Before the wait's next look (every 0.5 s), `dw explain b.md` takes lock 7 and runs `rm -f "$EXPLAIN/rendered.json"`.
4. rendered.json never names page 1 again. After 10 seconds the first call prints "page 1 written, but the panel did not confirm it rendered (HUD closed?)" and exits 3. Page 1's diagram errors are never printed.

**F2: another version's report taken as the confirmation (`AckFresh`, out/ack-fresh.out).**

1. `dw explain a.md` builds page 1 and starts waiting.
2. Before the panel reports it, `dw explain c.md --page 1` (or `--replace`) takes lock 7 and rewrites page 1.
3. The panel renders the new version, and rendered.json names page 1.
4. The first call takes that report as its own and prints the diagram count and errors of the other version.

The reverse order breaks it the same way: a panel still rendering the old version reports after the rewrite's `rm -f rendered.json`, and the rewriting call prints the old version's errors. rendered.json carries the page number only, not which build of that page was rendered.

## Fixed findings

None yet.

## Scope

- **Verified:** every order of the steps of two new pages, one `--page` rewrite and one `--clear`, with the panel loading any listed page at any moment and reporting late. Page numbers go up to 4.
- **Assumed:** hold_lock excludes every other holder (flock). Each index.json and rendered.json write is one rename or one small write (`jq ... > part && mv`, Swift `.atomic`).
- **Left out:**
  - File-system failures. A failing record_page leaves the page in the panel but not in the record and prints a retry command, so `RecordMatchesPanel` is claimed only for runs where no file operation fails.
  - Locks 8 and 9 themselves. They are always taken inside lock 7 on these paths, and hold_lock gives up after `DW_LOCK_WAIT`, so they cannot deadlock.
  - The code cache (`explain_code_held`, lock 9). `explain_code_clear`'s own comment says a read may put an entry back after a clear, harmlessly.
  - `cmd_record`, `explain_rebuild` and `dw start`, which also take lock 7 or move the record pointer.
  - Runs without a running record, dw handout's renderer, and time beyond "the 10-second wait can run out whenever rendered.json does not name the page".
- A pass covers this model, not scripts/dw itself.

## Changing the model

- `DwExplain.tla` is the model, `MC.tla` the scenario, `<check>.cfg` one check each, `check.sh` the runner.
- A new property needs its own `.cfg` and `run` line, and a broken copy that breaks it: add a `Variant` value to the model and a `mutant-*.cfg`, as `unlock-early` does.
- A bigger scenario (three new pages, two clears) goes in `MCCalls` and `MCKind` of MC.tla. The state count grows fast, so keep the run under a minute.

## When changes skipped this check

Use the pstack `/maintain-formal-verification-skill` skill to bring the model, coverage.tsv and the sync commit back in line with the code.
