"""Tests for scripts/cli-review.sh, scripts/check-ci-status.sh (incremental-review-OFF
merge gate, CR_WAIT_INITIAL_REVIEW, CR_CLI_LOG, CR_CLI_MODE, CR_OCR_SHA, review jq filter,
API error resilience, and CI verdict), and scripts/ensure-cli-ignore.sh.

Run from anywhere: python3 tests/run_tests.py
The fakes in tests/bin stand in for gh and the CodeRabbit CLI, and a throwaway git repo
stands in for the PR checkout, so no CodeRabbit review is spent and nothing reaches GitHub.
Scripts run under /bin/bash (bash 3.2 on macOS), the oldest bash the skill can meet.
"""
import glob
import json
import os
import shutil
import subprocess
import tempfile

T = os.path.dirname(os.path.abspath(__file__))
S = os.path.join(os.path.dirname(T), "scripts")
BASH = "/bin/bash" if os.path.exists("/bin/bash") else "bash"
FAKE_CLI = os.path.join(T, "bin", "coderabbit-fake")
WORK = tempfile.mkdtemp(prefix="coderabbit-resolver-tests-")
REPO = os.path.join(WORK, "repo")
FIX = os.path.join(WORK, "fixtures")
LOGS = os.path.join(WORK, "logs")
results = []


def git(*args):
    # Hooks and signing from the user's global config must not run in the throwaway repo.
    cmd = ["git", "-C", REPO, "-c", "core.hooksPath=/dev/null", "-c", "commit.gpgsign=false"] + list(args)
    return subprocess.run(cmd, check=True, capture_output=True, text=True).stdout.strip()


def commit(name):
    with open(os.path.join(REPO, name), "w") as f:
        f.write(name + "\n")
    git("add", name)
    git("-c", "user.name=test", "-c", "user.email=test@example.invalid", "commit", "-q", "-m", name)
    return git("rev-parse", "HEAD")


# History: PR_BASE (on origin/main) -> INITIAL_COMMIT (PR first commit) -> HEAD (fix commit) -> NEWHEAD.
os.makedirs(REPO)
os.makedirs(FIX)
git("init", "-q")
git("checkout", "-q", "-b", "main")
PR_BASE = commit("base.txt")
git("remote", "add", "origin", REPO)
git("fetch", "-q", "origin")
git("checkout", "-q", "-b", "feat")
INITIAL_COMMIT = commit("feature.txt")
HEAD = commit("fix.txt")
NEWHEAD = git("commit-tree", "HEAD^{tree}", "-p", "HEAD", "-m", "follow-up fix")
OTHER = "a" * 40  # unrelated commit outside PR history


def fixture(name, lines):
    path = os.path.join(FIX, name)
    with open(path, "w") as f:
        for line in lines:
            f.write((line if isinstance(line, str) else json.dumps(line)) + "\n")
    return path


def meta(head, pr=1, base_commit=PR_BASE, owner="o", repo="r"):
    return {"type": "resolver_meta", "owner": owner, "repo": repo, "pr": pr, "head": head, "base": "main", "baseCommit": base_commit}


def finding(i, sev="minor"):
    return {"type": "finding", "severity": sev, "fileName": f"src/f{i}.ts",
            "comment": f"Finding {i} first line\nsecond line", "codegenInstructions": "do x", "suggestions": ""}


def done(n, status="review_completed"):
    return {"type": "complete", "status": status, "findings": n}


OK0 = fixture("ok0.jsonl", [meta(HEAD), {"type": "heartbeat"}, "Update available: 0.7.7", done(0)])
F2 = fixture("f2.jsonl", [meta(HEAD), finding(1, "major"), finding(2), done(2)])
ERR = fixture("err.jsonl", [meta(HEAD), {"type": "error", "message": "Rate limit exceeded. Try again in 12 minutes."}])
NOMETA = fixture("nometa.jsonl", [done(0)])
MISMATCH = fixture("mismatch.jsonl", [meta(OTHER), done(0)])
INITIAL_LOG = fixture("initial-commit.jsonl", [meta(INITIAL_COMMIT), finding(1), done(1)])
BASE_COMMIT_LOG = fixture("base-commit.jsonl", [meta(PR_BASE), done(0)])
OTHER_PR_LOG = fixture("other-pr.jsonl", [meta(INITIAL_COMMIT, pr=99), finding(1), done(1)])
OTHER_REPO_LOG = fixture("other-repo.jsonl", [meta(HEAD, repo="other-repo"), done(0)])
NOT_ANCESTOR = fixture("notancestor-f1.jsonl", [meta(OTHER), finding(1), done(1)])
FAILED = fixture("status-other.jsonl", [meta(HEAD), {"type": "complete", "status": "review_failed", "findings": 0}])
REUSED = fixture("reused.jsonl", [meta(HEAD), {"type": "status", "phase": "setting_up"},
                                  {"type": "complete", "status": "review_completed", "findings": 0, "reused": True,
                                   "message": "No fresh detailed file review was performed in this run."}])
REPORTED_MORE = fixture("reported-more.jsonl", [meta(HEAD), finding(1), done(3)])
NOSTATUS = fixture("nostatus.jsonl", [meta(HEAD), {"type": "complete"}])
ARRAY = fixture("array-findings.jsonl", [meta(HEAD), {"type": "complete", "status": "completed", "findings": [{"a": 1}, {"b": 2}]}])
INCOMPLETE = fixture("incomplete.jsonl", [meta(HEAD), finding(1)])
EMPTY = fixture("empty.jsonl", [])
BELOW_NEWHEAD = fixture("below-newhead-f1.jsonl", [meta(HEAD), finding(1), done(1)])

# Large (>200KB) walkthrough comment ending with cooldown text to catch pipefail SIGPIPE regressions.
BIG_WALKTHROUGH_FILE = os.path.join(FIX, "big-walkthrough.txt")
with open(BIG_WALKTHROUGH_FILE, "w") as f:
    f.write("<!-- walkthrough_start -->\n## Walkthrough\n" + ("x" * 210000) + "\nRate limit exceeded: try again in 5 minutes.\n")


def run(name, args, expect, env=None, contains=(), absent=(), cwd=REPO):
    e = dict(os.environ)
    e["PATH"] = os.path.join(T, "bin") + os.pathsep + e["PATH"]
    e["CR_CLI_LOG_DIR"] = LOGS
    e["FAKE_HEAD"] = HEAD
    e["FAKE_PR_COMMITS"] = f"{INITIAL_COMMIT}\n{HEAD}"
    for k in ("CR_CLI_LOG", "CR_CLI_ACCEPT", "CR_CLI_MODE", "CR_OCR_SHA", "CR_WAIT_INITIAL_REVIEW",
              "CR_POST_GRACE_POLLS", "CR_CLI_BIN", "FAKE_BUILD", "FAKE_CHECKS", "FAKE_CR_DESC",
              "FAKE_CR_RUN_TITLE", "FAKE_COMMENT", "FAKE_COMMENT_FILE", "FAKE_COMMENT_AUTHOR",
              "FAKE_ISSUE_COMMENTS_API_FAIL", "FAKE_REVIEW_IDS",
              "FAKE_REVIEWS_JSON", "FAKE_REVIEWS_API_FAIL", "FAKE_REVIEWS_DELAY_POLLS",
              "FAKE_PR_COMMENTS_JSON", "FAKE_PR_COMMENTS_API_FAIL", "FAKE_PR_COMMITS_API_FAIL",
              "FAKE_COMPARE_STATUS", "FAKE_HEAD_FIRST", "FAKE_HEAD_LATER",
              "FAKE_HEAD_LATER_AFTER", "FAKE_BODY"):
        e.pop(k, None)
    e["CR_CHECK_INTERVAL"] = "1"
    e["CR_POST_GRACE_POLLS"] = "0"
    e["FAKE_STATE"] = tempfile.mkdtemp(dir=WORK, prefix="state-")
    if env:
        e.update(env)
    p = subprocess.run([BASH] + args, env=e, cwd=cwd, capture_output=True, text=True, timeout=180)
    out = p.stdout + p.stderr
    missing = [c for c in contains if c not in out]
    present = [a for a in absent if a in out]
    ok = p.returncode == expect and not missing and not present
    results.append(ok)
    print(("PASS" if ok else "FAIL"), "|", name, "| exit", p.returncode, "expected", expect)
    if not ok:
        if missing:
            print("  missing:", missing)
        if present:
            print("  unexpected:", present)
        print("  " + out.replace("\n", "\n  "))
    return out


def check(name, ok, detail=""):
    results.append(ok)
    print(("PASS" if ok else "FAIL"), "|", name, "" if ok else detail)


def newest_log():
    logs = sorted(glob.glob(os.path.join(LOGS, "o", "r", "pr1-*.jsonl")), key=os.path.getmtime)
    return logs[-1]


CR = os.path.join(S, "cli-review.sh")
V = [CR, "--verify"]
FAKE = {"CR_CLI_BIN": FAKE_CLI}

# --verify: single-pass initial CLI review accepts HEAD or a PR ancestor commit, never baseCommit or other PRs
run("verify: 0 findings on HEAD", V + [OK0, HEAD], 0)
run("verify: 0 findings but 1 accepted", V + [OK0, HEAD, "1"], 1, contains=["has 0 finding(s) and 1 were accounted for"])
run("verify: 2 findings, none accepted", V + [F2, HEAD], 1)
run("verify: 2 findings, 2 accepted", V + [F2, HEAD, "2"], 0)
run("verify: error event", V + [ERR, HEAD], 1, contains=["not a completed review"])
run("verify: no resolver_meta", V + [NOMETA, HEAD], 1, contains=["no resolver_meta"])
run("verify: reviewed unrelated commit", V + [MISMATCH, HEAD], 1, contains=["neither HEAD"])
run("verify: PR initial commit ancestor accepted once findings accounted for", V + [INITIAL_LOG, HEAD, "1", "o", "r", "1"], 0,
    contains=["covers initial review for HEAD"])
run("verify: PR initial commit ancestor refused if findings not accounted for", V + [INITIAL_LOG, HEAD, "0", "o", "r", "1"], 1)
run("verify: base branch commit (baseCommit) refused even though it is an ancestor", V + [BASE_COMMIT_LOG, HEAD, "0", "o", "r", "1"], 1,
    contains=["base branch commit"])
run("verify: log from another PR refused", V + [OTHER_PR_LOG, HEAD, "1", "o", "r", "1"], 1,
    contains=["belongs to PR #99, not PR #1"])
run("verify: log from another repo refused", V + [OTHER_REPO_LOG, HEAD, "0", "o", "r", "1"], 1,
    contains=["belongs to repo 'other-repo', not 'r'"])
run("verify: non-ancestor commit refused even with accepted findings", V + [NOT_ANCESTOR, HEAD, "1"], 1,
    contains=["neither HEAD"])
run("verify: non-git directory falls back to GitHub Compare API and accepts PR ancestor",
    V + [INITIAL_LOG, HEAD, "1", "o", "r", "1"], 0,
    env={"FAKE_COMPARE_STATUS": "ahead"}, contains=["verified via GitHub API"], cwd=WORK)
run("verify: non-git directory refuses diverged commit",
    V + [INITIAL_LOG, HEAD, "1", "o", "r", "1"], 1,
    env={"FAKE_COMPARE_STATUS": "diverged"}, cwd=WORK)
run("verify: failed status", V + [FAILED, HEAD], 1, contains=["status=review_failed"])
run("verify: reused run is refused", V + [REUSED, HEAD], 1, contains=["reused an earlier result"])
run("verify: complete count above streamed findings", V + [REPORTED_MORE, HEAD, "1"], 1, contains=["findings=3"])
run("verify: complete count honoured", V + [REPORTED_MORE, HEAD, "3"], 0)
run("verify: complete event without status", V + [NOSTATUS, HEAD], 0)
run("verify: findings given as an array", V + [ARRAY, HEAD, "2"], 0)
run("verify: findings array unaccepted", V + [ARRAY, HEAD], 1)
run("verify: no complete event", V + [INCOMPLETE, HEAD, "1"], 1)
run("verify: empty log", V + [EMPTY, HEAD], 1, contains=["not found or empty"])
run("verify: missing log", V + [os.path.join(FIX, "nope.jsonl"), HEAD], 1)
run("verify: accept is not a number", V + [OK0, HEAD, "x"], 1, contains=["whole number"])
run("verify: too few arguments", V + [OK0], 1, contains=["Usage"])

# review mode: preconditions & outcomes
run("review: CLI not installed", [CR, "o", "r", "1"], 5, env={"CR_CLI_BIN": "/nonexistent/coderabbit"},
    contains=["not installed", "/open-code-review-delegate"])
run("review: CLI signed out", [CR, "o", "r", "1"], 5, env={**FAKE, "FAKE_AUTH": "fail"},
    contains=["auth login", "/open-code-review-delegate"])
run("review: PR not open", [CR, "o", "r", "1"], 1, env={**FAKE, "FAKE_PR_STATE": "MERGED"}, contains=["is MERGED"])
run("review: PR number not numeric", [CR, "o", "r", "abc"], 1, env=FAKE, contains=["Usage"])
run("review: checkout is not the PR head", [CR, "o", "r", "1"], 1, env={**FAKE, "FAKE_HEAD": OTHER}, contains=["is not the PR head"])
run("review: no arguments", [CR], 1)
run("review: 0 findings", [CR, "o", "r", "1"], 0, env={**FAKE, "FAKE_MODE": "zero"}, contains=["0 finding(s)", "Gate: CR_CLI_MODE=1 CR_CLI_LOG="])
log = newest_log()
with open(log) as f:
    first = json.loads(f.readline())
with open(log + ".stderr") as f:
    stderr = f.read()
check("review: log starts with resolver_meta for HEAD and PR_BASE",
      first["type"] == "resolver_meta" and first["head"] == HEAD and first["baseCommit"] == PR_BASE and first["pr"] == 1, first)
check("review: CLI ran with --agent --committed --base-commit <merge base> --fresh",
      f"review --agent --committed --base-commit {PR_BASE} --fresh" in stderr, stderr)
run("verify: the 0-finding log it wrote", V + [log, HEAD, "0", "o", "r", "1"], 0)
run("review: 2 findings", [CR, "o", "r", "1"], 4, env={**FAKE, "FAKE_MODE": "findings"},
    contains=["#1 [major] src/a.ts: Guard against null.", "#2 [minor] src/b.ts: Rename x to count", "CR_CLI_MODE=1 CR_CLI_LOG=", "CR_CLI_ACCEPT=2"])
run("verify: the 2-finding log with both accepted", V + [newest_log(), HEAD, "2", "o", "r", "1"], 0)
run("review: CLI rate limited (error event)", [CR, "o", "r", "1"], 6, env={**FAKE, "FAKE_MODE": "ratelimit"},
    contains=["Rate limit exceeded", "rate limited as well", "/open-code-review-delegate"])
run("review: scope too large", [CR, "o", "r", "1"], 7, env={**FAKE, "FAKE_MODE": "scope"}, contains=["Review scope too large", "candidate:"])
run("review: CLI rate limited (stderr only)", [CR, "o", "r", "1"], 6, env={**FAKE, "FAKE_MODE": "stderr-ratelimit"},
    contains=["/open-code-review-delegate"])
run("review: signed out mid-run (stderr only)", [CR, "o", "r", "1"], 5, env={**FAKE, "FAKE_MODE": "stderr-auth"},
    contains=["/open-code-review-delegate"])
run("review: CLI crash", [CR, "o", "r", "1"], 7, env={**FAKE, "FAKE_MODE": "crash"}, contains=["without a complete event", "boom"])
run("review: failed status", [CR, "o", "r", "1"], 7, env={**FAKE, "FAKE_MODE": "failed"}, contains=["not a completed review"])
run("review: reused run is refused", [CR, "o", "r", "1"], 7, env={**FAKE, "FAKE_MODE": "reused"},
    contains=["reused an earlier result", "is no review of"], absent=["Gate: CR_CLI_LOG="])

# check-ci-status.sh: incremental-review-OFF merge gate
C = [os.path.join(S, "check-ci-status.sh"), "o", "r", "1", "20"]
C_SHORT = [os.path.join(S, "check-ci-status.sh"), "o", "r", "1", "2"]
WALKTHROUGH = "<!-- walkthrough_start -->\n## Walkthrough\nok"
NO_BOT_REVIEW = {"FAKE_REVIEWS_JSON": "[]"}
CLEAN_LINE = "No actionable comments were generated in the recent review."
CLEAN_SUMMARY = ("<!-- This is an auto-generated comment: summarize by coderabbit.ai -->\n"
                 "<!-- recent_review_status_start -->\n\n" + CLEAN_LINE + "\n\n"
                 "<!-- recent_review_status_end -->\n" + WALKTHROUGH)

# Core incremental-review-OFF flow
run("gate: initial review exists + no CodeRabbit check on fix HEAD + CI green -> passes immediately", C, 0,
    env={"FAKE_CHECKS": "lint|pass|SUCCESS\ntest|pass|SUCCESS\nbuild|pass|SUCCESS", "FAKE_REVIEW_IDS": "101"},
    contains=["initial CodeRabbit review exists", "incremental re-review on " + HEAD[:7] + " is not required",
              "All checks passed.", "VERIFIED_SHA=" + HEAD])
run("gate: initial review exists + skipped/neutral CodeRabbit check on fix HEAD + CI green -> passes", C, 0,
    env={"FAKE_CHECKS": "build|pass|SUCCESS\nCodeRabbit|skipping|NEUTRAL", "FAKE_REVIEW_IDS": "101",
         "FAKE_CR_DESC": "Review skipped: incremental reviews are disabled"},
    contains=["initial CodeRabbit review exists", "All checks passed.", "VERIFIED_SHA=" + HEAD])
run("gate: empty-body CHANGES_REQUESTED review counts as valid initial review", C, 0,
    env={"FAKE_CHECKS": "build|pass|SUCCESS",
         "FAKE_REVIEWS_JSON": '[{"id":1,"user":{"login":"coderabbitai[bot]"},"state":"CHANGES_REQUESTED","body":""}]'},
    contains=["initial CodeRabbit review exists", "VERIFIED_SHA=" + HEAD])
run("gate: empty-body COMMENTED review with inline CodeRabbit comment counts as valid initial review", C, 0,
    env={"FAKE_CHECKS": "build|pass|SUCCESS",
         "FAKE_REVIEWS_JSON": '[{"id":1,"user":{"login":"coderabbitai[bot]"},"state":"COMMENTED","body":""}]',
         "FAKE_PR_COMMENTS_JSON": '[{"id":50,"user":{"login":"coderabbitai[bot]"}}]'},
    contains=["initial CodeRabbit review exists", "VERIFIED_SHA=" + HEAD])
run("gate: empty-body COMMENTED review with zero inline comments does not count as initial review", C, 3,
    env={"FAKE_CHECKS": "build|pass|SUCCESS\nCodeRabbit|pass|SUCCESS",
         "FAKE_REVIEWS_JSON": '[{"id":1,"user":{"login":"coderabbitai[bot]"},"state":"COMMENTED","body":""}]',
         "FAKE_PR_COMMENTS_JSON": "[]", "FAKE_CR_DESC": "Review completed", "FAKE_COMMENT": WALKTHROUGH},
    contains=["REVIEW_MISSING_REASON=no_review_object"])
run("gate: reviews API error retries and times out instead of dropping bot with exit 3", C_SHORT, 2,
    env={"FAKE_CHECKS": "build|pass|SUCCESS", "FAKE_REVIEWS_API_FAIL": "1"},
    contains=["Failed to fetch PR reviews", "TIMEOUT_REASON=api_error"], absent=["REVIEW_MISSING_REASON"])
run("gate: large (>200KB) walkthrough comment does not false-positive as rate-limited under pipefail", C, 3,
    env={**NO_BOT_REVIEW, "FAKE_CR_DESC": "Review completed", "FAKE_COMMENT_FILE": BIG_WALKTHROUGH_FILE},
    contains=["REVIEW_MISSING_REASON=no_review_object"], absent=["REVIEW_MISSING_REASON=rate_limited"])
run("gate: initial review exists + pending CI -> waits and times out with ci_pending", C_SHORT, 2,
    env={"FAKE_CHECKS": "build|pending|IN_PROGRESS", "FAKE_REVIEW_IDS": "101"},
    contains=["TIMEOUT_REASON=ci_pending", "fake checks"], absent=["All checks passed.", "Unable to fetch checks"])
run("gate: initial review exists + failed CI -> blocks with exit 1", C, 1,
    env={"FAKE_CHECKS": "build|fail|FAILURE", "FAKE_REVIEW_IDS": "101"},
    contains=["1 check(s) did not pass", "- build: fail (FAILURE)"])
run("gate: initial review exists + cancelled CI -> blocks with exit 1", C, 1,
    env={"FAKE_CHECKS": "build|cancel|CANCELLED", "FAKE_REVIEW_IDS": "101"},
    contains=["- build: cancel (CANCELLED)"])
run("gate: initial review exists + timed-out CI -> blocks with exit 1", C, 1,
    env={"FAKE_CHECKS": "build|fail|TIMED_OUT", "FAKE_REVIEW_IDS": "101"},
    contains=["- build: fail (TIMED_OUT)"])
run("gate: initial review exists + approval-waiting CI -> blocks with exit 1", C, 1,
    env={"FAKE_CHECKS": "build|fail|ACTION_REQUIRED", "FAKE_REVIEW_IDS": "101"},
    contains=["- build: fail (ACTION_REQUIRED)"])
run("gate: initial review exists + skipped/neutral CI check -> passes", C, 0,
    env={"FAKE_CHECKS": "build|pass|SUCCESS\ne2e|skipping|SKIPPED\nlint|skipping|NEUTRAL", "FAKE_REVIEW_IDS": "101"},
    contains=["All 3 CI check(s) finished:", "All checks passed."])
run("gate: only failing/cancelled CI checks are listed", C, 1,
    env={"FAKE_CHECKS": "build|pass|SUCCESS\ne2e|fail|TIMED_OUT\nlint|fail|FAILURE", "FAKE_REVIEW_IDS": "101"},
    contains=["2 check(s) did not pass", "- e2e: fail (TIMED_OUT)", "- lint: fail (FAILURE)"], absent=["- build:"])
run("gate: CodeRabbit alone is not green CI (reports no_ci_checks)", C_SHORT, 2,
    env={"FAKE_CHECKS": "CodeRabbit|pass|SUCCESS", "FAKE_REVIEW_IDS": "101"},
    contains=["No CI checks besides CodeRabbit", "TIMEOUT_REASON=no_ci_checks"])

# Missing initial bot review (PR has 0 bot reviews)
run("gate: 0 bot reviews + CodeRabbit check absent -> waits and times out", C_SHORT, 2,
    env={**NO_BOT_REVIEW, "FAKE_CHECKS": "build|pass|SUCCESS"},
    contains=["Waiting for initial CodeRabbit review", "TIMEOUT_REASON=initial_review_pending"], absent=["All checks passed."])
run("gate: 0 bot reviews + CodeRabbit check pending -> waits and times out", C_SHORT, 2,
    env={**NO_BOT_REVIEW, "FAKE_CHECKS": "build|pass|SUCCESS\nCodeRabbit|pending|IN_PROGRESS"},
    contains=["Waiting for initial CodeRabbit review", "TIMEOUT_REASON=initial_review_pending"], absent=["All checks passed."])
run("gate: 0 bot reviews + Review in progress verdict waits instead of dropping bot with exit 3", C_SHORT, 2,
    env={**NO_BOT_REVIEW, "FAKE_CR_DESC": "Review in progress"},
    contains=["initial review still running", "TIMEOUT_REASON=initial_review_pending"], absent=["cli-review.sh", "REVIEW_MISSING_REASON"])
run("gate: 0 bot reviews + CodeRabbit check failed -> exit 3 (fallback, not CI failure exit 1)", C, 3,
    env={**NO_BOT_REVIEW, "FAKE_CHECKS": "build|pass|SUCCESS\nCodeRabbit|fail|FAILURE"},
    contains=["CodeRabbit check failed", "REVIEW_MISSING_REASON=bot_check_failed"])
run("gate: 0 bot reviews + rate limited -> exit 3 asks for single initial CLI/OCR review", C, 3,
    env={**NO_BOT_REVIEW},
    contains=["no initial review ran", "REVIEW_MISSING_REASON=rate_limited", "cli-review.sh"])
run("gate: 0 bot reviews + neutral rate-limited check run -> exit 3", C, 3,
    env={**NO_BOT_REVIEW, "FAKE_CHECKS": "build|pass|SUCCESS\nCodeRabbit|skipping|NEUTRAL",
         "FAKE_CR_DESC": "", "FAKE_CR_RUN_TITLE": "Review rate limited", "FAKE_COMMENT": WALKTHROUGH},
    contains=['"Review rate limited" — no initial review ran', "REVIEW_MISSING_REASON=rate_limited"])
run("gate: 0 bot reviews + cooldown comment without literal rate-limit text -> exit 3", C, 3,
    env={**NO_BOT_REVIEW, "FAKE_CR_DESC": "Review completed",
         "FAKE_COMMENT": "Please wait **14 minutes** before requesting another review."},
    contains=["rate-limit notice (cooldown)", "REVIEW_MISSING_REASON=rate_limited"])
run("gate: 0 bot reviews + failed CI blocks before missing-review exit 3", C, 1,
    env={**NO_BOT_REVIEW, "FAKE_BUILD": "fail|FAILURE"},
    contains=["- build: fail (FAILURE)"], absent=["cli-review.sh"])

# A review with zero findings posts only a summary comment, no review object
run("gate: 0 bot reviews + summary comment says the review found nothing -> passes", C, 0,
    env={**NO_BOT_REVIEW, "FAKE_CR_DESC": "Review completed", "FAKE_COMMENT": CLEAN_SUMMARY},
    contains=["initial CodeRabbit review exists", "VERIFIED_SHA=" + HEAD], absent=["REVIEW_MISSING_REASON"])
run("gate: clean summary comment + failed CI -> still blocks with exit 1", C, 1,
    env={**NO_BOT_REVIEW, "FAKE_BUILD": "fail|FAILURE", "FAKE_COMMENT": CLEAN_SUMMARY},
    contains=["- build: fail (FAILURE)"], absent=["VERIFIED_SHA="])
run("gate: a person writing the clean-review line does not count as a review", C, 3,
    env={**NO_BOT_REVIEW, "FAKE_CR_DESC": "Review completed", "FAKE_COMMENT": CLEAN_LINE,
         "FAKE_COMMENT_AUTHOR": "someone"},
    contains=["REVIEW_MISSING_REASON=no_review_object"], absent=["VERIFIED_SHA="])
run("gate: CodeRabbit quoting the clean-review line mid-sentence does not count as a review", C, 3,
    env={**NO_BOT_REVIEW, "FAKE_CR_DESC": "Review completed", "FAKE_COMMENT": "> You asked about: " + CLEAN_LINE},
    contains=["REVIEW_MISSING_REASON=no_review_object"], absent=["VERIFIED_SHA="])
run("gate: issue comments API error retries and times out instead of dropping bot with exit 3", C_SHORT, 2,
    env={**NO_BOT_REVIEW, "FAKE_CR_DESC": "Review completed", "FAKE_ISSUE_COMMENTS_API_FAIL": "1"},
    contains=["Failed to fetch PR reviews", "TIMEOUT_REASON=api_error"], absent=["REVIEW_MISSING_REASON"])

# Initial review wait mode (`CR_WAIT_INITIAL_REVIEW=1`): skips CI wait
WAIT_INITIAL = {"CR_WAIT_INITIAL_REVIEW": "1"}
run("wait-initial: review already exists passes even while CI is pending", C_SHORT, 0,
    env={**WAIT_INITIAL, "FAKE_CHECKS": "build|pending|IN_PROGRESS", "FAKE_REVIEW_IDS": "101"},
    contains=["Initial CodeRabbit review present", "INITIAL_REVIEW_COUNT=1"])
run("wait-initial: summary comment says the review found nothing -> review present", C_SHORT, 0,
    env={**WAIT_INITIAL, **NO_BOT_REVIEW, "FAKE_CHECKS": "build|pending|IN_PROGRESS\nCodeRabbit|pass|SUCCESS",
         "FAKE_CR_DESC": "Review completed", "FAKE_COMMENT": CLEAN_SUMMARY},
    contains=["INITIAL_REVIEW_COUNT=1"], absent=["REVIEW_MISSING_REASON"])
run("wait-initial: publication delay after check completion is absorbed by grace polls", C, 0,
    env={**WAIT_INITIAL, "CR_POST_GRACE_POLLS": "2", "FAKE_REVIEWS_DELAY_POLLS": "1",
         "FAKE_CR_DESC": "Review completed", "FAKE_COMMENT": WALKTHROUGH},
    contains=["waiting for review publication (1/2)", "Initial CodeRabbit review present"])
run("wait-initial: Review in progress keeps polling until timeout without dropping bot", C_SHORT, 2,
    env={**WAIT_INITIAL, **NO_BOT_REVIEW, "FAKE_CR_DESC": "Review in progress"},
    contains=["initial review still running", "TIMEOUT_REASON=initial_review_pending"], absent=["cli-review.sh"])
run("wait-initial: 0 reviews + CodeRabbit pending waits and times out", C_SHORT, 2,
    env={**WAIT_INITIAL, **NO_BOT_REVIEW, "FAKE_CHECKS": "build|pass|SUCCESS\nCodeRabbit|pending|IN_PROGRESS"},
    contains=["Waiting for initial CodeRabbit review", "TIMEOUT_REASON=initial_review_pending"])
run("wait-initial: 0 reviews + CodeRabbit failed exits 3 for fallback", C, 3,
    env={**WAIT_INITIAL, **NO_BOT_REVIEW, "FAKE_CHECKS": "build|pass|SUCCESS\nCodeRabbit|fail|FAILURE"},
    contains=["CodeRabbit check failed", "REVIEW_MISSING_REASON=bot_check_failed"])
run("wait-initial: 0 reviews + rate-limited exits 3 immediately without waiting for CI", C, 3,
    env={**WAIT_INITIAL, **NO_BOT_REVIEW, "FAKE_CHECKS": "build|pending|IN_PROGRESS\nCodeRabbit|skipping|NEUTRAL",
         "FAKE_CR_DESC": "", "FAKE_CR_RUN_TITLE": "Review rate limited"},
    contains=['"Review rate limited" — no initial review ran', "REVIEW_MISSING_REASON=rate_limited"])

# CLI mode and fallback single-pass review
run("gate: CLI mode without log or OCR SHA -> exit 3", C, 3,
    env={"CR_CLI_MODE": "1", "FAKE_CHECKS": "build|pass|SUCCESS"},
    contains=["CLI mode", "REVIEW_MISSING_REASON=fallback_required"])
run("gate: CLI mode ignores leftover bot review until CLI log or OCR SHA is given", C, 3,
    env={"CR_CLI_MODE": "1", "FAKE_REVIEW_IDS": "101", "FAKE_CHECKS": "build|pass|SUCCESS"},
    contains=["CLI mode", "REVIEW_MISSING_REASON=fallback_required"], absent=["All checks passed."])
run("gate: CLI mode with 0-finding log on HEAD -> passes", C, 0,
    env={"CR_CLI_MODE": "1", "CR_CLI_LOG": OK0, "FAKE_CHECKS": "build|pass|SUCCESS"},
    contains=["Accepted: the CLI review covers", "All checks passed.", "VERIFIED_SHA=" + HEAD])
run("gate: CLI mode with initial CLI log on PR ancestor after fix push -> passes without 2nd CLI review", C, 0,
    env={"CR_CLI_MODE": "1", "FAKE_HEAD": NEWHEAD, "FAKE_PR_COMMITS": f"{INITIAL_COMMIT}\n{HEAD}\n{NEWHEAD}",
         "CR_CLI_LOG": BELOW_NEWHEAD, "CR_CLI_ACCEPT": "1", "FAKE_CHECKS": "build|pass|SUCCESS"},
    contains=["covers initial review for HEAD", "All checks passed.", "VERIFIED_SHA=" + NEWHEAD])
run("gate: CLI mode refuses another PR's CLI log even when commit is an ancestor", C, 3,
    env={"CR_CLI_MODE": "1", "CR_CLI_LOG": OTHER_PR_LOG, "CR_CLI_ACCEPT": "1", "FAKE_CHECKS": "build|pass|SUCCESS"},
    contains=["belongs to PR #99, not PR #1", "REVIEW_MISSING_REASON=fallback_invalid"])
run("gate: CLI mode refuses base-branch commit log", C, 3,
    env={"CR_CLI_MODE": "1", "CR_CLI_LOG": BASE_COMMIT_LOG, "FAKE_CHECKS": "build|pass|SUCCESS"},
    contains=["base branch commit", "REVIEW_MISSING_REASON=fallback_invalid"])
run("gate: CLI mode with ancestor CLI log but findings not accounted for -> exit 3", C, 3,
    env={"CR_CLI_MODE": "1", "FAKE_HEAD": NEWHEAD, "FAKE_PR_COMMITS": f"{INITIAL_COMMIT}\n{HEAD}\n{NEWHEAD}",
         "CR_CLI_LOG": BELOW_NEWHEAD, "CR_CLI_ACCEPT": "0", "FAKE_CHECKS": "build|pass|SUCCESS"},
    contains=["Not merge-ready"])
run("gate: CLI mode with reused log -> exit 3", C, 3,
    env={"CR_CLI_MODE": "1", "CR_CLI_LOG": REUSED, "FAKE_CHECKS": "build|pass|SUCCESS"},
    contains=["reused an earlier result", "Not merge-ready"])
run("gate: CLI mode with failed CI blocks first", C, 1,
    env={"CR_CLI_MODE": "1", "CR_CLI_LOG": OK0, "FAKE_CHECKS": "build|fail|FAILURE"},
    contains=["- build: fail (FAILURE)"], absent=["CLI mode: verifying"])
run("gate: fallback CLI log replaces missing initial bot review", C, 0,
    env={**NO_BOT_REVIEW, "CR_CLI_LOG": OK0, "FAKE_CHECKS": "build|pass|SUCCESS"},
    contains=["Accepted: the CLI review covers", "All checks passed."])

# Open Code Review (`CR_OCR_SHA`) single-pass fallback
run("gate: Open Code Review on HEAD passes (case-insensitive SHA)", C, 0,
    env={"CR_CLI_MODE": "1", "CR_OCR_SHA": HEAD.upper(), "FAKE_CHECKS": "build|pass|SUCCESS"},
    contains=["Accepted: the Open Code Review on " + HEAD[:7], "VERIFIED_SHA=" + HEAD])
run("gate: Open Code Review on PR initial commit ancestor passes after fix push", C, 0,
    env={"CR_CLI_MODE": "1", "CR_OCR_SHA": INITIAL_COMMIT, "FAKE_CHECKS": "build|pass|SUCCESS"},
    contains=["Accepted: the Open Code Review on " + INITIAL_COMMIT[:7] + " covers " + HEAD[:7], "VERIFIED_SHA=" + HEAD])
run("gate: Open Code Review on PR initial commit passes from non-git directory via Compare API", C, 0,
    env={"CR_CLI_MODE": "1", "CR_OCR_SHA": INITIAL_COMMIT, "FAKE_COMPARE_STATUS": "ahead",
         "FAKE_CHECKS": "build|pass|SUCCESS"},
    contains=["verified via GitHub API", "VERIFIED_SHA=" + HEAD], cwd=WORK)
run("gate: Open Code Review on base-branch commit (not in PR commits) refused", C, 3,
    env={"CR_CLI_MODE": "1", "CR_OCR_SHA": PR_BASE, "FAKE_CHECKS": "build|pass|SUCCESS"},
    contains=["is not a commit on PR #1", "REVIEW_MISSING_REASON=fallback_invalid"])
run("gate: Open Code Review on unrelated commit refused", C, 3,
    env={"CR_CLI_MODE": "1", "CR_OCR_SHA": OTHER, "FAKE_CHECKS": "build|pass|SUCCESS"},
    contains=["is not a commit on PR #1", "Not merge-ready"])
run("gate: Open Code Review short SHA refused", C, 3,
    env={"CR_CLI_MODE": "1", "CR_OCR_SHA": HEAD[:7], "FAKE_CHECKS": "build|pass|SUCCESS"},
    contains=["full 40-char", "Not merge-ready"])

# Concurrent push while checks/verification run
run("gate: HEAD moving during check read triggers re-read", C, 0,
    env={"FAKE_CHECKS": "build|pass|SUCCESS", "FAKE_REVIEW_IDS": "101", "FAKE_HEAD_FIRST": OTHER},
    contains=["HEAD moved", "CI checks on " + HEAD[:7], "VERIFIED_SHA=" + HEAD])
PUSHED = {"FAKE_HEAD_LATER": NEWHEAD, "FAKE_HEAD_LATER_AFTER": "2"}
run("gate: push during verification re-checks new HEAD and reports new VERIFIED_SHA", C, 0,
    env={**PUSHED, "FAKE_CHECKS": "build|pass|SUCCESS", "FAKE_REVIEW_IDS": "101"},
    contains=["HEAD moved while checks were verified", "VERIFIED_SHA=" + NEWHEAD],
    absent=["VERIFIED_SHA=" + HEAD])
PUSHED_UNRELATED = {"FAKE_HEAD_LATER": OTHER, "FAKE_HEAD_LATER_AFTER": "2"}
run("gate: push to unrelated commit invalidates OCR SHA", C, 3,
    env={**PUSHED_UNRELATED, "CR_CLI_MODE": "1", "CR_OCR_SHA": HEAD, "FAKE_CHECKS": "build|pass|SUCCESS",
         "FAKE_PR_COMMITS": OTHER},
    contains=["HEAD moved while checks were verified", "is not a commit on PR #1", "Not merge-ready"],
    absent=["VERIFIED_SHA="])

# ensure-cli-ignore.sh
EI = [os.path.join(S, "ensure-cli-ignore.sh"), "o", "r", "1"]
run("ignore: adds marker to an empty body", EI, 0, env={"FAKE_BODY": ""}, contains=["Added @coderabbitai ignore"])
run("ignore: appends marker to an existing body", EI, 0, env={"FAKE_BODY": "## Summary\nDone."}, contains=["Added @coderabbitai ignore"])
run("ignore: leaves a body that already has the marker", EI, 0,
    env={"FAKE_BODY": "## Summary\n\n@coderabbitai ignore\n"},
    contains=["already has @coderabbitai ignore"], absent=["Added @coderabbitai ignore"])
run("ignore: PR number not numeric", EI[:-1] + ["abc"], 1, contains=["Usage"])

print()
print(f"{sum(results)}/{len(results)} passed")
if all(results):
    shutil.rmtree(WORK)
else:
    print("kept for debugging:", WORK)
raise SystemExit(0 if all(results) else 1)
