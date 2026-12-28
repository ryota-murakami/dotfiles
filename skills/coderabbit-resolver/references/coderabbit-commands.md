# CodeRabbit Commands & Behavior Reference (Incremental Review OFF)

## Behavior With Incremental Review OFF

- CodeRabbit runs **one initial review** when a PR is opened (or retargeted onto a reviewed base branch).
- Follow-up pushes do not trigger incremental re-reviews: new `HEAD` commits typically have no `CodeRabbit` check (or a `skipped` / `neutral` check) and no new `PullRequestReview` object.
- Inline threads do not auto-resolve on push; resolve them explicitly via GraphQL `resolveReviewThread` (`scripts/resolve-threads.sh`).

## PR Description Commands

Must be placed in the **PR description** (not an issue comment):

| Command | Purpose |
|---------|---------|
| `@coderabbitai ignore` | Permanently disable automatic bot reviews for this PR (`scripts/ensure-cli-ignore.sh`). |

## PR Comment Commands (Reference)

| Command | Purpose |
|---------|---------|
| `@coderabbitai resolve` | Fallback to resolve all CodeRabbit threads at once (prefer GraphQL `resolveReviewThread`) |
| `@coderabbitai rate limit` | Check remaining review quota without spending a review |
| `@coderabbitai configuration` | Show current CodeRabbit config |

## Initial Review Rate-Limit Signals

When CodeRabbit hits its rate limit during an initial review:
- It posts a cooldown issue comment (e.g. `"Rate limit exceeded"`, `"wait X minutes before requesting another review"`) and/or sets a commit status or neutral check run titled `"Review rate limited"`.
- `scripts/check-ci-status.sh` reads commit statuses, check-run titles, and the latest non-walkthrough issue comment, returning exit `3` with `REVIEW_MISSING_REASON=rate_limited`.

## CodeRabbit CLI (`scripts/cli-review.sh`)

Runs:

```bash
coderabbit review --agent --committed --base-commit <merge-base> --fresh
```

- Persists JSONL events (`resolver_meta`, `finding`, `status`, `heartbeat`, `complete`, `error`) under `~/.local/state/coderabbit-resolver/<owner>/<repo>/`.
- `finding` fields: `severity` (`critical`, `major`, `minor`, `trivial`, `info`), `fileName`, `comment`, `codegenInstructions`, `suggestions`.
- `--verify <log> <head_sha> [accepted_findings] [owner] [repo] [pr_number]` confirms a completed, fresh (`reused != true`) initial review belonging to this PR (excluding `baseCommit` and other PRs) that equals or precedes `<head_sha>`, using local git ancestry or GitHub Compare API.
- Never pass `--use-credits` unless the user explicitly asks.

## Review Comment Structure

- **Actionable inline comments**: Resolvable GraphQL review threads (`PRRT_` IDs).
- **Nitpick comments**: Lower-priority suggestions (`_🔧 Nitpick_`).
- **Outside-diff comments**: Embedded in `PullRequestReview.body` (no `PRRT_` ID); track in the audit table.
- **Walkthrough / summary comment**: Issue comment edited in place by CodeRabbit (not a review object).
- **Review with zero findings**: CodeRabbit may post no `PullRequestReview` at all. The only sign is the line `No actionable comments were generated in the recent review` in the summary comment. `scripts/check-ci-status.sh` counts it as the initial review.
