---
name: coderabbit-resolver
description: "Single-pass CodeRabbit PR resolver for repos with incremental review OFF: wait for the initial review (or run a single CLI / Open Code Review fallback), fix findings once, resolve threads, wait for CI, and merge. Supports single PR, `--bulk`, and `cli` mode."
argument-hint: "[pr-number|--bulk] [cli]"
---

## Agent Compatibility

- **Scripts path**: resolve `SKILL_SCRIPTS` from the installed skills root (`~/.agents/skills/coderabbit-resolver/scripts`, `~/.claude/skills/coderabbit-resolver/scripts`, `~/.cursor/skills/coderabbit-resolver/scripts`, `~/.gemini/config/skills/coderabbit-resolver/scripts`, or `~/.codex/skills/coderabbit-resolver/scripts`).
- **Codex / Cursor**: translate `ScheduleWakeup` to the host agent's timer/wakeup mechanism (never use a top-level shell `sleep`; internal `sleep` inside `scripts/*.sh` is fine).

<essential_principles>
## Core Rules (Incremental Review OFF)

CodeRabbit's **Incremental review** setting is **OFF**: the GitHub bot reviews a PR once after creation and skips follow-up pushes. Run review as a **single pass**, then gate merge on green CI:

1. **Wait for one initial review, then move straight to CI after fixes.** Confirm an initial review exists before merging. Once you push fixes for its findings (or CI fixes), proceed straight to thread resolution and CI checks — skip waiting for or requesting any follow-up bot review.
2. **Fallback once on missing initial review or `cli` mode.** If `cli` / `--cli` is passed, or the bot fails to produce an initial review (rate-limited, paused, skipped, or bot check failed), add `@coderabbitai ignore` to the PR description (`ensure-cli-ignore.sh`) and run **one** initial review with `cli-review.sh` (or `/open-code-review-delegate` if the CLI exits 5 or 6). Never wait out a cooldown window; see `workflows/review-loop.md` Step 1b for the exact flags.
3. **GraphQL thread resolution & false-positive replies.** Resolve inline threads via GraphQL `resolveReviewThread` (`resolve-threads.sh`; no REST API exists). Track outside-diff findings from `PullRequestReview.body` in the audit table. For a false-positive inline finding, leave the code unchanged, reply in that line-level thread addressed to `@coderabbitai` with code/test evidence (only explain the evidence, with no bot review trigger), then resolve the thread.
4. **Validate before commit & safe merge.** Run `pnpm validate` (or repo validation) and fix any failure before committing. Fix CI failures even if unrelated to the PR (max 3 attempts). Merge only `VERIFIED_SHA` from `check-ci-status.sh` via `--match-head-commit "$VERIFIED_SHA"`, retarget stacked PRs before deleting the remote branch, and never use `gh pr merge --delete-branch`.
</essential_principles>

<intake>
```
/coderabbit-resolver <PR_NUMBER>       # Single PR (initial bot review -> fix -> CI -> merge)
/coderabbit-resolver 17                # PR #17
/coderabbit-resolver 17 cli            # PR #17 via single CLI review; bot ignored
/coderabbit-resolver cli               # Current-branch PR via single CLI review
/coderabbit-resolver --bulk            # All open PRs (oldest first)
/coderabbit-resolver --bulk cli        # All open PRs via single CLI review
```

Parse arguments: `cli` / `--cli` enables CLI mode; `--bulk` selects bulk processing; the first all-digit token is `PR_NUMBER` (auto-detect via `gh pr view --json number -q .number` if omitted).
</intake>

<routing>
| Input | Action |
|-------|--------|
| Single PR (number or current branch) | Read and follow `workflows/review-loop.md` |
| `--bulk` | Read and follow `workflows/bulk-loop.md` |
| `cli` / `--cli` (with either) | Same workflow with `CLI_MODE=1` |
</routing>

<reference_index>
## Files

- `workflows/review-loop.md` — Single-PR workflow (initial review → fix → commit/push → resolve → CI → merge)
- `workflows/bulk-loop.md` — Sequential multi-PR orchestrator (oldest first)
- `references/github-graphql-api.md` — GraphQL/REST queries and mutations
- `references/coderabbit-commands.md` — CodeRabbit behavior, CLI flags, and comment structure
- `scripts/check-ci-status.sh` — Initial-review wait (`CR_WAIT_INITIAL_REVIEW=1`) and CI + initial-review merge gate
- `scripts/cli-review.sh` — Single local CodeRabbit CLI review and `--verify` check
- `scripts/resolve-threads.sh` — Resolve all unresolved CodeRabbit inline threads
- `scripts/ensure-cli-ignore.sh` — Idempotently add `@coderabbitai ignore` to the PR description
</reference_index>

<success_criteria>
Single PR:
- [ ] Initial review completed (bot review on PR, or single CLI / Open Code Review fallback with PR comment evidence)
- [ ] Every inline finding fixed or answered (`@coderabbitai` false-positive reply with evidence), and 0 unresolved CodeRabbit threads remain
- [ ] Every outside-diff review-body finding audited (`FIXED` with evidence or `SKIPPED` with reason)
- [ ] Local validation passed before every commit and push
- [ ] All non-CodeRabbit CI checks green on `VERIFIED_SHA` (`check-ci-status.sh` exit 0)
- [ ] PR merged at `VERIFIED_SHA`, stacked PRs retargeted, remote and local branches cleaned up

Bulk (`--bulk`):
- [ ] Every open PR processed oldest first as `MERGED` or `SKIPPED` (with reason), summary table reported, working tree clean on default branch
</success_criteria>
