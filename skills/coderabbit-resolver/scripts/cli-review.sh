#!/usr/bin/env bash
# cli-review.sh — Run a single initial CodeRabbit CLI review when no PR-side initial review exists
#                 (bot rate-limited/failed on initial review, reviews paused/skipped, or `cli` mode)
#
# Usage: bash cli-review.sh <owner> <repo> <pr_number>
#        bash cli-review.sh --verify <log> <head_sha> [accepted_findings] [owner] [repo] [pr_number]
# Example: bash cli-review.sh laststance corelive 17
#
# Review mode runs, in the current git checkout of the PR head:
#   coderabbit review --agent --committed --base-commit <merge base with origin/<PR base>> --fresh
# and saves the event stream (JSON Lines) to
#   ${CR_CLI_LOG_DIR:-~/.local/state/coderabbit-resolver}/<owner>/<repo>/pr<N>-<sha12>-<UTC time>.jsonl
# The first line is a `resolver_meta` event recording owner, repo, pr, head, base, and baseCommit
# so check-ci-status.sh can verify that the PR itself received an initial CLI review (either on
# HEAD or on an ancestor commit belonging to the same PR after fix commits were pushed).
#
# @param owner - GitHub repository owner
# @param repo - GitHub repository name
# @param pr_number - Pull request number
# @returns Review mode:
#          Exit 0 when the review completed with 0 findings
#          Exit 4 when the review completed with findings (audit and fix once, then wait for CI)
#          Exit 1 on a usage or precondition error (local HEAD is not the PR head, ...)
#          Exit 5 when the CLI is not installed or not signed in (fall back to Open Code Review)
#          Exit 6 when the CLI refused the review over its own rate limit or quota (fall back to Open Code Review)
#          Exit 7 on any other CLI error (scope too large, network, no complete event, or `"reused": true`)
#          Verify mode:
#          Exit 0 when <log> is a completed, fresh run with exactly [accepted_findings] findings
#                 whose reviewed commit belongs to this PR (not baseCommit) and equals or precedes <head_sha>
#          Exit 1 otherwise
#
# Environment:
#   CR_CLI_BIN      CLI executable (default: coderabbit)
#   CR_CLI_LOG_DIR  log root (default: ~/.local/state/coderabbit-resolver)

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CLI="${CR_CLI_BIN:-coderabbit}"
LOG_ROOT="${CR_CLI_LOG_DIR:-$HOME/.local/state/coderabbit-resolver}"
USAGE="Usage: $0 <owner> <repo> <pr_number> | $0 --verify <log> <head_sha> [accepted_findings] [owner] [repo] [pr_number]"
RATE_LIMIT_RE='rate.?limit|quota|too many (requests|reviews)|limit (reached|exceeded)'
AUTH_RE='not (signed|logged) in|not authenticated|unauthori[sz]ed|login required'

# Print the log's events of one type, one JSON object per line; skip non-JSON lines.
events() {
  jq -cR --arg t "$2" 'fromjson? | select(type == "object" and .type == $t)' "$1"
}

# Normalize a commit SHA to lowercase for case-insensitive comparison.
lower_sha() {
  printf '%s' "$1" | tr '[:upper:]' '[:lower:]'
}

# Status of the last complete event, or empty when the run never completed.
complete_status() {
  events "$1" complete | tail -1 | jq -r '.status // "completed"'
}

# Detect a cached run that skipped reading files again ("reused": true).
reused_run() {
  [ "$(events "$1" complete | tail -1 | jq -r '.reused // false')" = "true" ]
}

# Findings in a log: the larger of streamed finding events and the complete event's count.
count_findings() {
  local streamed reported
  streamed=$(events "$1" finding | wc -l | tr -d ' ')
  reported=$(events "$1" complete | tail -1 |
    jq -r '(.findings // 0) | if type == "array" then length elif type == "number" then . else (tonumber? // 0) end')
  reported=${reported:-0}
  if [ "$reported" -gt "$streamed" ]; then echo "$reported"; else echo "$streamed"; fi
}

# Verify that <reviewed> is a commit on this PR (after <base_commit>) that equals or precedes <head>.
# Checks local git first when both commits are present, and falls back to GitHub APIs
# (pulls/<pr>/commits + compare) when running outside a full git clone or with an unfetched HEAD.
#
# @param reviewed - Reviewed 40-char commit SHA (lowercase)
# @param head - Current PR HEAD 40-char commit SHA (lowercase)
# @param base_commit - Base merge-commit SHA from resolver_meta (may be empty)
# @param owner - Optional GitHub owner for API fallback
# @param repo - Optional GitHub repo for API fallback
# @param pr - Optional PR number for API commit-membership check
# @returns 0 if reviewed covers head for this PR, 1 otherwise
commit_covers_head() {
  local reviewed="$1" head="$2" base_commit="${3:-}" owner="${4:-}" repo="${5:-}" pr="${6:-}"

  # A commit equal to the PR's baseCommit has zero PR commits reviewed and cannot satisfy the gate.
  if [ -n "$base_commit" ] && [ "$reviewed" = "$base_commit" ]; then
    echo "  The reviewed commit ${reviewed:0:12} is the base branch commit, not a commit on this PR."
    return 1
  fi

  # When PR coordinates are provided and reviewed != head, confirm reviewed belongs to this PR's commits
  # so a parent PR or main-branch commit cannot pass as an ancestor.
  if [ "$reviewed" != "$head" ] && [ -n "$owner" ] && [ -n "$repo" ] && [ -n "$pr" ]; then
    local pr_commits
    if ! pr_commits=$(gh api "repos/$owner/$repo/pulls/$pr/commits?per_page=100" --paginate --jq '.[].sha' 2>/dev/null); then
      echo "  Could not fetch commits for PR #$pr to confirm ${reviewed:0:12} belongs to this PR."
      return 1
    fi
    if ! grep -qiFx "$reviewed" <<<"$pr_commits"; then
      echo "  Commit ${reviewed:0:12} is not part of PR #$pr (it may belong to the base branch or another PR)."
      return 1
    fi
  fi

  if [ "$reviewed" = "$head" ]; then
    return 0
  fi

  # Local git check when both commits exist in the local object store.
  if git cat-file -e "${reviewed}^{commit}" 2>/dev/null && git cat-file -e "${head}^{commit}" 2>/dev/null; then
    if git merge-base --is-ancestor "$reviewed" "$head" 2>/dev/null; then
      # If base_commit is also present locally, confirm reviewed descends strictly from base_commit.
      if [ -n "$base_commit" ] && git cat-file -e "${base_commit}^{commit}" 2>/dev/null; then
        if ! git merge-base --is-ancestor "$base_commit" "$reviewed" 2>/dev/null; then
          echo "  Commit ${reviewed:0:12} does not descend from PR base ${base_commit:0:12}."
          return 1
        fi
      fi
      echo "  CLI review on ancestor ${reviewed:0:12} covers initial review for HEAD ${head:0:12}."
      return 0
    fi
    return 1
  fi

  # Fallback for non-git directories, shallow clones, or an unfetched remote HEAD: ask GitHub Compare API.
  if [ -n "$owner" ] && [ -n "$repo" ]; then
    local compare_status
    compare_status=$(gh api "repos/$owner/$repo/compare/${reviewed}...${head}" --jq '.status // empty' 2>/dev/null || true)
    if [ "$compare_status" = "identical" ] || [ "$compare_status" = "ahead" ]; then
      echo "  CLI review on ancestor ${reviewed:0:12} covers initial review for HEAD ${head:0:12} (verified via GitHub API)."
      return 0
    fi
  fi

  return 1
}

# Verify that <log> is a completed, fresh initial CLI review covering <head_sha> for this PR.
# Called by check-ci-status.sh (when CR_CLI_LOG is set) and by tests/run_tests.py.
#
# @param log - Path to JSONL log written by cli-review.sh
# @param head - Current PR HEAD commit SHA
# @param accept - Number of accounted-for findings (default 0)
# @param owner - Optional expected repository owner
# @param repo - Optional expected repository name
# @param pr - Optional expected PR number
# @returns 0 if valid, 1 otherwise
verify() {
  local log="$1" head accept="${3:-0}" expect_owner="${4:-}" expect_repo="${5:-}" expect_pr="${6:-}"
  local meta_line reviewed base_commit log_owner log_repo log_pr status errors found

  head=$(lower_sha "$2")
  case "$accept" in
    ''|*[!0-9]*) echo "  accepted_findings must be a whole number, got '$accept'."; return 1 ;;
  esac
  if [ ! -s "$log" ]; then
    echo "  CLI log not found or empty: $log"
    return 1
  fi

  meta_line=$(events "$log" resolver_meta | head -1)
  reviewed=$(lower_sha "$(jq -r '.head // empty' <<<"$meta_line")")
  base_commit=$(lower_sha "$(jq -r '.baseCommit // empty' <<<"$meta_line")")
  log_owner=$(jq -r '.owner // empty' <<<"$meta_line")
  log_repo=$(jq -r '.repo // empty' <<<"$meta_line")
  log_pr=$(jq -r '.pr // empty' <<<"$meta_line")
  status=$(complete_status "$log")
  errors=$(events "$log" error | wc -l | tr -d ' ')
  found=$(count_findings "$log")
  echo "  CLI review: reviewed=${reviewed:0:12} head=${head:0:12} status=${status:-none} findings=$found accepted=$accept errors=$errors"

  if [ -z "$reviewed" ]; then
    echo "  The log has no resolver_meta line, so cli-review.sh did not write it."
    return 1
  fi
  if [ -n "$expect_owner" ] && [ "$log_owner" != "$expect_owner" ]; then
    echo "  The log belongs to owner '$log_owner', not '$expect_owner'."
    return 1
  fi
  if [ -n "$expect_repo" ] && [ "$log_repo" != "$expect_repo" ]; then
    echo "  The log belongs to repo '$log_repo', not '$expect_repo'."
    return 1
  fi
  if [ -n "$expect_pr" ] && [ "$log_pr" != "$expect_pr" ]; then
    echo "  The log belongs to PR #$log_pr, not PR #$expect_pr."
    return 1
  fi
  # A complete event with no status, "completed", or "review_completed" marks a finished review.
  if [ "$errors" -gt 0 ] || ! [[ "$status" =~ ^(review_)?completed?$ ]]; then
    echo "  The log is not a completed review."
    return 1
  fi
  if reused_run "$log"; then
    echo "  The run reused an earlier result and read no file again: it is no review of this commit. Run cli-review.sh again."
    return 1
  fi
  if [ "$found" -ne "$accept" ]; then
    echo "  The run has $found finding(s) and $accept were accounted for. Audit every finding, fix/skip as needed, and pass CR_CLI_ACCEPT=$found."
    return 1
  fi
  if commit_covers_head "$reviewed" "$head" "$base_commit" "$expect_owner" "$expect_repo" "$expect_pr"; then
    return 0
  fi
  echo "  The review ran on ${reviewed:0:12}, which is neither HEAD ${head:0:12} nor a valid PR ancestor of it. Run cli-review.sh on this PR."
  return 1
}

if [ "${1:-}" = "--verify" ]; then
  if [ $# -lt 3 ]; then
    echo "$USAGE"
    exit 1
  fi
  if verify "$2" "$3" "${4:-0}" "${5:-}" "${6:-}" "${7:-}"; then exit 0; else exit 1; fi
fi

OWNER="${1:?$USAGE}"
REPO="${2:?$USAGE}"
PR_NUMBER="${3:?$USAGE}"
case "$PR_NUMBER" in
  ''|*[!0-9]*) echo "$USAGE"; exit 1 ;;
esac

# 1. Confirm CLI is installed and authenticated.
if ! command -v "$CLI" >/dev/null 2>&1; then
  echo "CodeRabbit CLI ($CLI) is not installed (https://docs.coderabbit.ai/cli). Fall back to Open Code Review (/open-code-review-delegate)."
  exit 5
fi
AUTH_FAILED=0
AUTH_OUT=$("$CLI" auth status 2>&1) || AUTH_FAILED=1
if [ "$AUTH_FAILED" -eq 1 ] || grep -qiE "$AUTH_RE" <<<"$AUTH_OUT"; then
  echo "CodeRabbit CLI is not signed in (\`$CLI auth login\` signs in). Fall back to Open Code Review (/open-code-review-delegate)."
  exit 5
fi

# 2. Confirm local checkout matches the PR head.
if ! PR_JSON=$(gh pr view "$PR_NUMBER" --repo "$OWNER/$REPO" --json headRefOid,baseRefName,state); then
  echo "Could not read PR #$PR_NUMBER in $OWNER/$REPO."
  exit 1
fi
PR_HEAD=$(jq -r .headRefOid <<<"$PR_JSON")
BASE=$(jq -r .baseRefName <<<"$PR_JSON")
PR_STATE=$(jq -r .state <<<"$PR_JSON")
if [ "$PR_STATE" != "OPEN" ]; then
  echo "PR #$PR_NUMBER is $PR_STATE; there is nothing to review."
  exit 1
fi
if ! LOCAL_HEAD=$(git rev-parse HEAD 2>/dev/null); then
  echo "Run this inside a git checkout of the PR branch."
  exit 1
fi
if [ "$LOCAL_HEAD" != "$PR_HEAD" ]; then
  echo "Local HEAD ${LOCAL_HEAD:0:12} is not the PR head ${PR_HEAD:0:12}. Check out the PR branch and pull (or push) until they match."
  exit 1
fi
if [ -n "$(git status --porcelain --untracked-files=no)" ]; then
  echo "Note: uncommitted changes are left out of the review (--committed)."
fi

# 3. Compare with the merge base on the PR's base branch.
if ! git fetch --quiet origin "$BASE"; then
  echo "Could not fetch $BASE from origin."
  exit 1
fi
if ! BASE_COMMIT=$(git merge-base HEAD "origin/$BASE" 2>/dev/null); then
  echo "HEAD and origin/$BASE have no merge base."
  exit 1
fi

# 4. Run the review once and persist the JSONL event stream.
LOG_DIR="$LOG_ROOT/$OWNER/$REPO"
mkdir -p "$LOG_DIR"
LOG="$LOG_DIR/pr${PR_NUMBER}-${PR_HEAD:0:12}-$(date -u +%Y%m%dT%H%M%SZ).jsonl"
jq -nc --arg owner "$OWNER" --arg repo "$REPO" --arg pr "$PR_NUMBER" \
  --arg head "$PR_HEAD" --arg base "$BASE" --arg baseCommit "$BASE_COMMIT" \
  --arg startedAt "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
  '{type: "resolver_meta", owner: $owner, repo: $repo, pr: ($pr | tonumber), head: $head, base: $base, baseCommit: $baseCommit, startedAt: $startedAt}' >"$LOG"

echo "Reviewing PR #$PR_NUMBER at ${PR_HEAD:0:12} against origin/$BASE (merge base ${BASE_COMMIT:0:12}) with the CodeRabbit CLI."
echo "This takes a few minutes. Log: $LOG"
CLI_EXIT=0
"$CLI" review --agent --committed --base-commit "$BASE_COMMIT" --fresh >>"$LOG" 2>"$LOG.stderr" || CLI_EXIT=$?

# 5. Summarize and return status code.
ERRORS=$(events "$LOG" error)
if [ -n "$ERRORS" ]; then
  echo ""
  echo "The CLI reported an error (exit $CLI_EXIT):"
  jq -r '"  " + ((.message // .error // .detail // .) | tostring)' <<<"$ERRORS" || true
  # Narrower scopes suggested by the CLI when the diff is too large.
  jq -r '(.candidates // []) | if type == "array" then .[] else . end | "  candidate: " + tostring' <<<"$ERRORS" || true
  if grep -qiE "$RATE_LIMIT_RE" <<<"$ERRORS"; then
    echo "The CLI is rate limited as well. Fall back to Open Code Review (/open-code-review-delegate)."
    exit 6
  fi
  exit 7
fi

STATUS=$(complete_status "$LOG")
if [ -z "$STATUS" ]; then
  echo ""
  echo "The CLI exited ($CLI_EXIT) without a complete event. Last lines of stderr:"
  tail -20 "$LOG.stderr" | sed 's/^/  /'
  if grep -qiE "$RATE_LIMIT_RE" "$LOG.stderr"; then
    echo "The CLI is rate limited as well. Fall back to Open Code Review (/open-code-review-delegate)."
    exit 6
  fi
  if grep -qiE "$AUTH_RE" "$LOG.stderr"; then
    echo "CodeRabbit CLI is not signed in (\`$CLI auth login\` signs in). Fall back to Open Code Review (/open-code-review-delegate)."
    exit 5
  fi
  exit 7
fi
if ! [[ "$STATUS" =~ ^(review_)?completed?$ ]]; then
  echo ""
  echo "The CLI finished with status \"$STATUS\", which is not a completed review. Log: $LOG"
  exit 7
fi
if reused_run "$LOG"; then
  echo ""
  echo "The CLI reused an earlier result and read no file again (\"reused\": true), so this run is no review of ${PR_HEAD:0:12}. Log: $LOG"
  exit 7
fi

FOUND=$(count_findings "$LOG")
echo ""
echo "CLI review $STATUS on ${PR_HEAD:0:12}: $FOUND finding(s). Log: $LOG"
if [ "$FOUND" -eq 0 ]; then
  echo "Gate: CR_CLI_MODE=1 CR_CLI_LOG=$LOG bash $SCRIPT_DIR/check-ci-status.sh $OWNER $REPO $PR_NUMBER"
  exit 0
fi

# Number findings so the audit table can cite them as CLI <log>#<n>.
events "$LOG" finding | jq -rs '
  to_entries[] | .key as $i | .value as $f
  | (($f.comment // "") | tostring | if . == "" then (($f.codegenInstructions // "") | tostring) else . end) as $text
  | "  #\($i + 1) [\($f.severity // "?")] \($f.fileName // "?"): \(($text | split("\n") | map(select(length > 0)) | .[0]) // "" | .[0:160])"'
echo ""
echo "Audit these findings, fix valid issues, commit and push, then run the CI merge gate (no second CLI review needed):"
echo "Full text: jq -cR 'fromjson? | select(.type == \"finding\")' $LOG"
echo "Gate: CR_CLI_MODE=1 CR_CLI_LOG=$LOG CR_CLI_ACCEPT=$FOUND bash $SCRIPT_DIR/check-ci-status.sh $OWNER $REPO $PR_NUMBER"
exit 4
