# Workflow: Bulk PR Processing (Incremental Review OFF)

<required_reading>
Read before proceeding:
1. `workflows/review-loop.md` (single-PR workflow executed per PR)
2. `references/github-graphql-api.md`
3. `references/coderabbit-commands.md`
</required_reading>

<process>

## Step 0: List All Open PRs

Fetch all open PRs oldest first:

```bash
REMOTE_URL=$(git remote get-url origin)
OWNER=$(echo "$REMOTE_URL" | sed -n 's/.*github.com[:/]\([^/]*\)\/.*/\1/p')
REPO=$(echo "$REMOTE_URL" | sed -n 's/.*github.com[:/][^/]*\/\([^.]*\).*/\1/p')
DEFAULT_BRANCH=$(gh repo view --json defaultBranchRef -q .defaultBranchRef.name)

gh pr list --state open --json number,title,createdAt \
  --jq 'sort_by(.createdAt) | .[] | "\(.number)\t\(.title)\t\(.createdAt)"'
```

If no open PRs exist, report to the user and stop. If invoked with `cli` or `--cli`, set `BULK_CLI_MODE=1` and pass `cli` (or export `CLI_MODE=1`) into every `review-loop.md` invocation.

## Step 1: Process Each PR (Oldest First)

For each `PR_NUMBER` in the list:

### 1a. Inspect Current State & Checkout

Check state and base branch **before** checking out (earlier merges may have retargeted or closed stacked PRs):

```bash
PR_META=$(gh pr view "$PR_NUMBER" --json state,baseRefName)
PR_STATE=$(jq -r .state <<<"$PR_META")
BASE_BRANCH=$(jq -r .baseRefName <<<"$PR_META")
```

- If `PR_STATE` is not `OPEN`, skip it.
- If `BASE_BRANCH` is another open PR's head branch, process that parent PR first.
- Then sync `$DEFAULT_BRANCH` and check out the PR:

```bash
git checkout "$DEFAULT_BRANCH"
git pull origin "$DEFAULT_BRANCH"
gh pr checkout "$PR_NUMBER"
```

### 1b. Execute `workflows/review-loop.md`

Run `workflows/review-loop.md` for `$PR_NUMBER` (with `CLI_MODE=1` if `BULK_CLI_MODE=1`).

### 1c. Record Result & Continue

- **Merged**: record `MERGED` (note `CLI fallback` / `Open Code Review` if used).
- **Blocked / failed**: record `SKIPPED` with reason, reset to `$DEFAULT_BRANCH` (`git checkout "$DEFAULT_BRANCH" && git pull origin "$DEFAULT_BRANCH"`), and continue to the next PR. Never abort the bulk run on one PR's failure.

## Step 2: Summary Report

```markdown
## Bulk Processing Complete

| PR | Title | Result | Notes |
|----|-------|--------|-------|
| #12 | Add auth middleware | MERGED | |
| #15 | Fix date parsing | MERGED | Initial CLI fallback |
| #18 | Update deps | SKIPPED | CI failure after 3 attempts (test-e2e) |

**Total: 2 merged, 1 skipped**
```

</process>

<error_handling>

- **Checkout failure**: record `SKIPPED` with reason and move to the next PR.
- **Merge conflicts after an earlier PR merged**: run `git fetch origin "$BASE_BRANCH" && git merge "origin/$BASE_BRANCH"` (never `rebase`), resolve auto-resolvable conflicts, validate, and push; if manual resolution is required, record `SKIPPED (merge conflict)`.
- **Stacked PRs retargeted by `review-loop.md` Step 8**: a retargeted PR may get its initial CodeRabbit review only after moving onto `$DEFAULT_BRANCH`; `review-loop.md` Step 1a handles waiting for that initial review (including the one-time wait if an old `Review skipped` status lingers right after reopen).
- **Network / API errors**: retry once after a short wait; if still failing, pause and report to the user.

</error_handling>
