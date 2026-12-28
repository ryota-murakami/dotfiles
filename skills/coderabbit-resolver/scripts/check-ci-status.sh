#!/usr/bin/env bash
# check-ci-status.sh — Merge gate & initial review waiter for PRs with incremental review OFF
#
# Usage: bash check-ci-status.sh <owner> <repo> <pr_number> [max_wait_seconds]
# Example: bash check-ci-status.sh laststance corelive 17 300
#
# With incremental review OFF, CodeRabbit reviews the PR once on creation and does NOT
# re-review follow-up fix pushes. This script operates in two modes:
#
# 1. Default merge gate (after fixing initial findings and pushing):
#    - Waits for all non-CodeRabbit CI checks on HEAD to finish green (no fail, cancel, or pending).
#    - Confirms an initial review exists for the PR: either any CodeRabbit bot review on the PR
#      (APPROVED, CHANGES_REQUESTED, non-empty review body, or inline review comments), its
#      summary comment saying the review found nothing, or a verified fallback initial review
#      (CR_CLI_LOG or CR_OCR_SHA covering a commit on this PR that equals or precedes HEAD).
#    - Prints `VERIFIED_SHA=<HEAD>` on exit 0.
#
# 2. Initial review wait (`CR_WAIT_INITIAL_REVIEW=1`, before auditing initial findings):
#    - Waits only for CodeRabbit's initial PR review to exist (does not wait for CI).
#    - Prints `INITIAL_REVIEW_COUNT=<n>` on exit 0.
#
# @param owner - GitHub repository owner
# @param repo - GitHub repository name
# @param pr_number - Pull request number
# @param max_wait_seconds - Maximum wait time in seconds (default: 300)
# @returns Exit 0 when all conditions pass (`VERIFIED_SHA=<sha>` or `INITIAL_REVIEW_COUNT=<n>`)
#          Exit 1 when one or more non-CodeRabbit CI checks failed or were cancelled
#          Exit 2 on timeout (`TIMEOUT_REASON=no_ci_checks|ci_pending|initial_review_pending|api_error`)
#          Exit 3 when no initial review exists (`REVIEW_MISSING_REASON=rate_limited|skipped_or_paused|bot_check_failed|no_review_object|fallback_required|fallback_invalid`)
#
# Environment (optional):
#   CR_WAIT_INITIAL_REVIEW  1 = wait only for CodeRabbit's initial review (skip CI wait)
#   CR_CLI_MODE             1 = ignore GitHub bot; require CR_CLI_LOG or CR_OCR_SHA
#   CR_CLI_LOG              path to log written by cli-review.sh
#   CR_CLI_ACCEPT           number of accounted-for findings in CR_CLI_LOG (default 0)
#   CR_OCR_SHA              full 40-char SHA reviewed by /open-code-review-delegate
#   CR_CHECK_INTERVAL       seconds between polls (default 10)
#   CR_POST_GRACE_POLLS     extra polls after a completed bot check before concluding no review posted (default 3)

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

OWNER="${1:?Usage: $0 <owner> <repo> <pr_number> [max_wait_seconds]}"
REPO="${2:?Usage: $0 <owner> <repo> <pr_number> [max_wait_seconds]}"
PR_NUMBER="${3:?Usage: $0 <owner> <repo> <pr_number> [max_wait_seconds]}"
MAX_WAIT="${4:-300}"
INTERVAL="${CR_CHECK_INTERVAL:-10}"
POST_GRACE_POLLS="${CR_POST_GRACE_POLLS:-3}"
ELAPSED=0
GRACE_POLLS_USED=0
TIMEOUT_REASON="timeout"
RATE_LIMIT_COMMENT_RE='rate.?limit|wait .*before requesting another review|try again in [0-9]+ ?(second|sec|minute|min|hour|hr)|available in (approximately )?[0-9]+ ?(second|sec|minute|min|hour|hr)|cooldown.*(minute|min|second|sec|hour|hr|review)'

head_sha() { gh pr view "$PR_NUMBER" --repo "$OWNER/$REPO" --json headRefOid -q .headRefOid 2>/dev/null || true; }
lower_sha() { printf '%s' "$1" | tr '[:upper:]' '[:lower:]'; }
count() { printf '%s\n' "$1" | grep -cE "$2" || true; }
wait_more() { sleep "$INTERVAL"; ELAPSED=$((ELAPSED + INTERVAL)); }

# Print formatted check rows (`name|bucket|state`).
#
# @param rows - Newline-delimited `name|bucket|state` rows
# @returns Prints indented status lines to stdout
print_check_rows() {
  printf '%s\n' "$1" | while IFS='|' read -r name bucket state; do
    echo "  [$bucket] $name ($state)"
  done
}

# Print instructions for running a single initial fallback review (CLI or Open Code Review).
#
# @returns Prints actionable fallback instructions to stdout
print_fallback_hint() {
  echo "  Run a single initial review with cli-review.sh and pass CR_CLI_MODE=1 CR_CLI_LOG."
  echo "  If the CLI is rate limited or unavailable (exit 5 or 6), run /open-code-review-delegate and pass CR_CLI_MODE=1 CR_OCR_SHA=<sha>."
}

# Fetch current PR checks as `name|bucket|state` rows.
#
# @returns 0 on success (prints rows), 1 on gh API failure
fetch_checks() {
  local raw
  if ! raw=$(gh pr checks "$PR_NUMBER" --repo "$OWNER/$REPO" --json name,bucket,state \
    --jq '.[] | "\(.name)|\(.bucket)|\(.state)"' 2>/dev/null); then
    return 1
  fi
  printf '%s\n' "$raw" | sed '/^$/d'
}

# Count valid initial CodeRabbit reviews on this PR across any commit_id.
# Recognizes APPROVED, CHANGES_REQUESTED (even with empty body), non-empty review bodies,
# and empty-bodied COMMENTED reviews that still posted inline review comments. A review with
# zero findings posts no review object, so its summary comment counts as well.
# Distinguishes GitHub API failure (returns 1) from a genuine 0-review history (returns 0).
#
# @returns 0 on API success (prints count to stdout), 1 on API failure
count_pr_reviews() {
  local review_ids review_count comment_ids comment_count clean_ids
  if ! review_ids=$(gh api "repos/$OWNER/$REPO/pulls/$PR_NUMBER/reviews?per_page=100" --paginate \
    --jq '.[] | select((.user.login == "coderabbitai" or .user.login == "coderabbitai[bot]") and (.state == "APPROVED" or .state == "CHANGES_REQUESTED" or ((.body // "") | length) > 0)) | .id' 2>/dev/null); then
    return 1
  fi
  review_count=$(count "$review_ids" '.')
  if [ "$review_count" -gt 0 ]; then
    echo "$review_count"
    return 0
  fi

  # Fall back to inline PR review comments to catch empty-bodied initial COMMENTED reviews.
  if ! comment_ids=$(gh api "repos/$OWNER/$REPO/pulls/$PR_NUMBER/comments?per_page=100" --paginate \
    --jq '.[] | select(.user.login == "coderabbitai" or .user.login == "coderabbitai[bot]") | .id' 2>/dev/null); then
    return 1
  fi
  comment_count=$(count "$comment_ids" '.')
  if [ "$comment_count" -gt 0 ]; then
    echo "1"
    return 0
  fi

  # A review with zero findings leaves only this line in CodeRabbit's summary comment.
  if ! clean_ids=$(gh api "repos/$OWNER/$REPO/issues/$PR_NUMBER/comments?per_page=100" --paginate \
    --jq '.[] | select((.user.login == "coderabbitai" or .user.login == "coderabbitai[bot]") and ((.body // "") | test("(^|\n)No actionable comments were generated in the recent review"))) | .id' 2>/dev/null); then
    return 1
  fi
  if [ -n "$clean_ids" ]; then
    echo "1"
  else
    echo "0"
  fi
  return 0
}

# Verify that an Open Code Review SHA belongs to this PR and equals or precedes HEAD.
# Called by verify_fallback_review when CR_OCR_SHA is set and CR_CLI_LOG is unset.
#
# @param ocr_sha - Full 40-char commit SHA reviewed by Open Code Review
# @param head - Current PR HEAD commit SHA
# @returns 0 if valid, 1 otherwise
verify_ocr_sha() {
  local ocr_sha head pr_commits compare_status
  if ! [[ "$1" =~ ^[0-9a-fA-F]{40}$ ]]; then
    echo "  CR_OCR_SHA must be a full 40-char commit SHA, got '$1'. Not merge-ready."
    return 1
  fi
  ocr_sha=$(lower_sha "$1")
  head=$(lower_sha "$2")

  # Confirm ocr_sha is a commit on this PR (blocks base-branch commits and other PRs' commits).
  if [ "$ocr_sha" != "$head" ]; then
    if ! pr_commits=$(gh api "repos/$OWNER/$REPO/pulls/$PR_NUMBER/commits?per_page=100" --paginate --jq '.[].sha' 2>/dev/null); then
      echo "  Could not fetch commits for PR #$PR_NUMBER to verify CR_OCR_SHA ${ocr_sha:0:7}. Not merge-ready."
      return 1
    fi
    if ! grep -qiFx "$ocr_sha" <<<"$pr_commits"; then
      echo "  The Open Code Review in CR_OCR_SHA (${ocr_sha:0:7}) is not a commit on PR #$PR_NUMBER. Not merge-ready."
      return 1
    fi
  fi

  if [ "$ocr_sha" = "$head" ]; then
    echo "  Accepted: the Open Code Review on ${ocr_sha:0:7} covers ${head:0:7}."
    return 0
  fi

  # Prefer local git ancestry when both commits exist locally; fall back to GitHub Compare API.
  if git cat-file -e "${ocr_sha}^{commit}" 2>/dev/null && git cat-file -e "${head}^{commit}" 2>/dev/null; then
    if git merge-base --is-ancestor "$ocr_sha" "$head" 2>/dev/null; then
      echo "  Accepted: the Open Code Review on ${ocr_sha:0:7} covers ${head:0:7}."
      return 0
    fi
  else
    compare_status=$(gh api "repos/$OWNER/$REPO/compare/${ocr_sha}...${head}" --jq '.status // empty' 2>/dev/null || true)
    if [ "$compare_status" = "identical" ] || [ "$compare_status" = "ahead" ]; then
      echo "  Accepted: the Open Code Review on ${ocr_sha:0:7} covers ${head:0:7} (verified via GitHub API)."
      return 0
    fi
  fi

  echo "  The Open Code Review in CR_OCR_SHA (${ocr_sha:0:7}) is neither HEAD ${head:0:7} nor an ancestor of it. Not merge-ready."
  return 1
}

# Verify a fallback CLI log (`CR_CLI_LOG`) or Open Code Review SHA (`CR_OCR_SHA`) against HEAD.
# Called by the merge gate when `CR_CLI_MODE=1` or when no initial bot review exists on the PR.
#
# @param head - Current PR HEAD commit SHA
# @returns 0 if a valid fallback review covers HEAD, 1 if missing or invalid
verify_fallback_review() {
  local head="$1"
  if [ -n "${CR_CLI_LOG:-}" ]; then
    echo "  Checking the CodeRabbit CLI review in CR_CLI_LOG..."
    if ! bash "$SCRIPT_DIR/cli-review.sh" --verify "$CR_CLI_LOG" "$head" "${CR_CLI_ACCEPT:-0}" "$OWNER" "$REPO" "$PR_NUMBER"; then
      echo "  That CLI review does not cover PR #$PR_NUMBER HEAD ${head:0:7} (see above). Not merge-ready."
      echo "REVIEW_MISSING_REASON=fallback_invalid"
      return 1
    fi
    echo "  Accepted: the CLI review covers PR #$PR_NUMBER (${head:0:7})."
    return 0
  fi

  if [ -n "${CR_OCR_SHA:-}" ]; then
    if ! verify_ocr_sha "$CR_OCR_SHA" "$head"; then
      echo "REVIEW_MISSING_REASON=fallback_invalid"
      return 1
    fi
    return 0
  fi

  print_fallback_hint
  echo "REVIEW_MISSING_REASON=fallback_required"
  return 1
}

# Classify why a PR has zero CodeRabbit reviews even though the bot check is not pending.
# Sets `MISSING_VERDICT` to one of: in_progress, rate_limited, skipped_or_paused, no_review_object.
#
# @param head - Current PR HEAD commit SHA
# @returns 0 (always sets MISSING_VERDICT)
classify_missing_bot_review() {
  local head="$1"
  local cr_status_desc cr_run_title cr_desc latest_cr_comment

  # Read both commit status description and check-run title; repositories receive one or the other.
  cr_status_desc=$(gh api "repos/$OWNER/$REPO/commits/$head/statuses" \
    --jq '[.[] | select(.context == "CodeRabbit")] | .[0].description // empty' 2>/dev/null || true)
  cr_run_title=$(gh api "repos/$OWNER/$REPO/commits/$head/check-runs?per_page=100" \
    --jq '[.check_runs[] | select(.name == "CodeRabbit")] | .[0].output.title // empty' 2>/dev/null || true)
  cr_desc="${cr_status_desc}${cr_status_desc:+${cr_run_title:+ / }}${cr_run_title}"

  case "$cr_desc" in
    *"rate limited"*|*"Rate limited"*|*"rate-limited"*)
      echo "  CodeRabbit verdict on ${head:0:7}: \"$cr_desc\" — no initial review ran."
      MISSING_VERDICT="rate_limited"
      return 0 ;;
    *"in progress"*|*"In progress"*|*"queued"*|*"Queued"*)
      echo "  CodeRabbit verdict on ${head:0:7}: \"$cr_desc\" — initial review still running."
      MISSING_VERDICT="in_progress"
      return 0 ;;
    *"paused"*|*"Paused"*|*"skipped"*|*"Skipped"*)
      echo "  CodeRabbit verdict on ${head:0:7}: \"$cr_desc\" — no initial review ran."
      MISSING_VERDICT="skipped_or_paused"
      return 0 ;;
    *) ;;
  esac

  # Per-issue comments endpoint ignores sort/direction; paginate ascending, base64 per body, and take tail -1.
  latest_cr_comment=$(gh api "repos/$OWNER/$REPO/issues/$PR_NUMBER/comments?per_page=100" --paginate \
    --jq '.[] | select(.user.login == "coderabbitai" or .user.login == "coderabbitai[bot]") | .body | @base64' 2>/dev/null | tail -1 | base64 -d 2>/dev/null || true)

  if [ -n "$latest_cr_comment" ]; then
    # Check walkthrough markers first (via here-string to avoid pipefail SIGPIPE SC2337):
    # real walkthrough footers mention rate-limit quota and must not false-positive as rate-limited.
    if ! grep -qE '<!-- walkthrough_start -->|^## Walkthrough' <<<"$latest_cr_comment" \
       && grep -qiE "$RATE_LIMIT_COMMENT_RE" <<<"$latest_cr_comment"; then
      echo "  Latest CodeRabbit comment is a rate-limit notice (cooldown) — no initial review ran."
      MISSING_VERDICT="rate_limited"
      return 0
    fi
  fi

  echo "  No CodeRabbit review object found on PR #$PR_NUMBER (verdict: \"${cr_desc:-<none>}\")."
  MISSING_VERDICT="no_review_object"
  return 0
}

# Handle the case where PR has 0 bot reviews (shared by initial-review wait and merge gate).
# Returns 0 when the caller should keep polling (pending, in_progress, or post-completion grace),
# or exits 3 with a structured REVIEW_MISSING_REASON when fallback review is required.
#
# @param head - Current PR HEAD commit SHA
# @param cr_checks - Newline-delimited CodeRabbit check rows (`name|bucket|state`)
# @returns 0 to continue polling; exits 3 if no initial bot review will arrive
handle_missing_bot_review() {
  local head="$1" cr_checks="$2"
  local cr_total cr_pending

  cr_total=$(count "$cr_checks" '.')
  cr_pending=$(count "$cr_checks" '\|pending\|')

  if [ "$(count "$cr_checks" '\|(fail|cancel)\|')" -gt 0 ]; then
    echo "CodeRabbit check failed and no initial review exists:"
    print_check_rows "$cr_checks"
    print_fallback_hint
    echo "REVIEW_MISSING_REASON=bot_check_failed"
    exit 3
  fi

  if [ "$cr_total" -eq 0 ] || [ "$cr_pending" -gt 0 ]; then
    GRACE_POLLS_USED=0
    TIMEOUT_REASON="initial_review_pending"
    echo "  Waiting for initial CodeRabbit review on ${head:0:7} (${ELAPSED}s elapsed)..."
    return 0
  fi

  classify_missing_bot_review "$head"
  if [ "$MISSING_VERDICT" = "in_progress" ]; then
    GRACE_POLLS_USED=0
    TIMEOUT_REASON="initial_review_pending"
    return 0
  fi

  # When the bot check finished without an explicit rate-limit/skip verdict, allow a short grace
  # window for GitHub to finish publishing the PullRequestReview object before dropping the bot.
  if [ "$MISSING_VERDICT" = "no_review_object" ] && [ "$GRACE_POLLS_USED" -lt "$POST_GRACE_POLLS" ]; then
    GRACE_POLLS_USED=$((GRACE_POLLS_USED + 1))
    TIMEOUT_REASON="initial_review_pending"
    echo "  Bot check finished without review object yet; waiting for review publication ($GRACE_POLLS_USED/$POST_GRACE_POLLS)..."
    return 0
  fi

  print_fallback_hint
  echo "REVIEW_MISSING_REASON=$MISSING_VERDICT"
  exit 3
}

# Mode 2: Wait for CodeRabbit's initial PR review only (skips CI wait).
if [ "${CR_WAIT_INITIAL_REVIEW:-0}" = 1 ]; then
  echo "Checking initial CodeRabbit review on PR #$PR_NUMBER..."
  while [ "$ELAPSED" -lt "$MAX_WAIT" ]; do
    if PR_REVIEWS=$(count_pr_reviews); then
      if [ "$PR_REVIEWS" -gt 0 ]; then
        echo "Initial CodeRabbit review present ($PR_REVIEWS review(s) on PR #$PR_NUMBER)."
        echo "INITIAL_REVIEW_COUNT=$PR_REVIEWS"
        exit 0
      fi
    else
      TIMEOUT_REASON="api_error"
      echo "  Failed to fetch PR reviews from GitHub API. Retrying..."
      wait_more
      continue
    fi

    HEAD_SHA=$(head_sha)
    if [ -z "$HEAD_SHA" ]; then
      TIMEOUT_REASON="api_error"
      echo "  Could not read PR head. Retrying..."
      wait_more
      continue
    fi

    if ! CHECKS=$(fetch_checks); then
      TIMEOUT_REASON="api_error"
      echo "  Failed to fetch PR checks from GitHub API. Retrying..."
      wait_more
      continue
    fi
    CR_CHECKS=$(printf '%s\n' "$CHECKS" | grep -iE '^[^|]*coderabbit' || true)

    handle_missing_bot_review "$HEAD_SHA" "$CR_CHECKS"
    wait_more
  done

  echo "Timeout after ${MAX_WAIT}s waiting for initial CodeRabbit review on PR #$PR_NUMBER."
  echo "TIMEOUT_REASON=$TIMEOUT_REASON"
  exit 2
fi

# Mode 1: Default merge gate (non-CodeRabbit CI green + initial review verified).
echo "Waiting for CI on PR #$PR_NUMBER..."

while [ "$ELAPSED" -lt "$MAX_WAIT" ]; do
  HEAD_SHA=$(head_sha)
  if [ -z "$HEAD_SHA" ]; then
    TIMEOUT_REASON="api_error"
    echo "  Could not read the PR head. Retrying..."
    wait_more
    continue
  fi

  if ! CHECKS=$(fetch_checks); then
    TIMEOUT_REASON="api_error"
    echo "  Failed to fetch PR checks from GitHub API. Retrying..."
    wait_more
    continue
  fi
  # Re-read if HEAD moved while checks were fetched.
  if [ "$(head_sha)" != "$HEAD_SHA" ]; then
    echo "  HEAD moved while the checks were read. Reading again..."
    wait_more
    continue
  fi

  CR_CHECKS=$(printf '%s\n' "$CHECKS" | grep -iE '^[^|]*coderabbit' || true)
  CI_CHECKS=$(printf '%s\n' "$CHECKS" | grep -viE '^[^|]*coderabbit' || true)
  CI_CHECKS=$(printf '%s\n' "$CI_CHECKS" | sed '/^$/d')

  CI_TOTAL=$(count "$CI_CHECKS" '.')
  CI_PENDING=$(count "$CI_CHECKS" '\|pending\|')

  if [ "${CR_CLI_MODE:-}" = 1 ]; then
    echo "  CI checks on ${HEAD_SHA:0:7}: $((CI_TOTAL - CI_PENDING))/$CI_TOTAL finished, CLI mode (${ELAPSED}s elapsed)"
  else
    echo "  CI checks on ${HEAD_SHA:0:7}: $((CI_TOTAL - CI_PENDING))/$CI_TOTAL finished (${ELAPSED}s elapsed)"
  fi

  # CodeRabbit alone is not CI; wait until at least one non-CodeRabbit CI check appears.
  if [ "$CI_TOTAL" -eq 0 ]; then
    TIMEOUT_REASON="no_ci_checks"
    echo "  No CI checks besides CodeRabbit on HEAD yet. Waiting..."
    wait_more
    continue
  fi

  # Wait for all non-CodeRabbit CI checks to complete.
  if [ "$CI_PENDING" -gt 0 ]; then
    TIMEOUT_REASON="ci_pending"
    wait_more
    continue
  fi

  echo ""
  echo "All $CI_TOTAL CI check(s) finished:"
  print_check_rows "$CI_CHECKS"

  # Judge CI first: fail and cancel block; pass and skipping (skipped, neutral) do not.
  NOT_PASSED=$(printf '%s\n' "$CI_CHECKS" | grep -E '\|(fail|cancel)\|' || true)
  if [ -n "$NOT_PASSED" ]; then
    echo ""
    echo "$(count "$NOT_PASSED" '.') check(s) did not pass:"
    printf '%s\n' "$NOT_PASSED" | while IFS='|' read -r name bucket state; do
      echo "  - $name: $bucket ($state)"
    done
    echo "  Fix these CI failures before merging. A cancelled or timed-out check blocks like a failed one."
    exit 1
  fi

  HAS_FALLBACK=0
  if [ -n "${CR_CLI_LOG:-}" ] || [ -n "${CR_OCR_SHA:-}" ]; then
    HAS_FALLBACK=1
  fi

  echo ""
  if [ "${CR_CLI_MODE:-}" = 1 ]; then
    echo "CLI mode: verifying initial CLI or Open Code Review (GitHub bot is disabled)."
    if ! verify_fallback_review "$HEAD_SHA"; then
      exit 3
    fi
  else
    if ! PR_REVIEWS=$(count_pr_reviews); then
      TIMEOUT_REASON="api_error"
      echo "  Failed to fetch PR reviews from GitHub API. Retrying..."
      wait_more
      continue
    fi
    if [ "$PR_REVIEWS" -gt 0 ]; then
      # Incremental review is OFF: any initial CodeRabbit review on this PR satisfies the review gate.
      echo "Confirmed: initial CodeRabbit review exists on PR #$PR_NUMBER ($PR_REVIEWS review(s)); incremental re-review on ${HEAD_SHA:0:7} is not required."
    elif [ "$HAS_FALLBACK" -eq 1 ]; then
      if ! verify_fallback_review "$HEAD_SHA"; then
        exit 3
      fi
    else
      handle_missing_bot_review "$HEAD_SHA" "$CR_CHECKS"
      wait_more
      continue
    fi
  fi

  # Re-check HEAD after verification so a concurrent push is never merged unverified.
  if [ "$(head_sha)" != "$HEAD_SHA" ]; then
    echo "  HEAD moved while checks were verified. Reading again..."
    wait_more
    continue
  fi

  echo ""
  echo "All checks passed."
  echo "VERIFIED_SHA=$HEAD_SHA"
  exit 0
done

echo ""
echo "Timeout after ${MAX_WAIT}s. Current status:"
echo "TIMEOUT_REASON=$TIMEOUT_REASON"
# gh exits 8 while checks are pending, so judge by the output and not by the exit code.
CHECK_TABLE=$(gh pr checks "$PR_NUMBER" --repo "$OWNER/$REPO" 2>/dev/null || true)
printf '%s\n' "${CHECK_TABLE:-(Unable to fetch checks)}"
exit 2
