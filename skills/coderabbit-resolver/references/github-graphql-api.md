# GitHub GraphQL & REST API Reference

## Query: Get All Review Threads

```bash
gh api graphql -f query='
query($owner: String!, $repo: String!, $pr: Int!) {
  repository(owner: $owner, name: $repo) {
    pullRequest(number: $pr) {
      reviewThreads(first: 100) {
        nodes {
          id
          isResolved
          isOutdated
          path
          line
          comments(first: 3) {
            nodes {
              body
              createdAt
              author { login }
              databaseId
            }
          }
        }
      }
    }
  }
}' -F owner="$OWNER" -F repo="$REPO" -F pr="$PR_NUMBER"
```

## Filter: Unresolved CodeRabbit Threads Only

```bash
gh api graphql -f query='...' | jq '
  .data.repository.pullRequest.reviewThreads.nodes
  | map(select(.isResolved == false))
  | map(select(.comments.nodes[0].author.login == "coderabbitai" or .comments.nodes[0].author.login == "coderabbitai[bot]"))
'
```

## Mutation: Resolve a Thread

```bash
THREAD_ID="PRRT_kwDOxxxxxxxxx"

gh api graphql -f query='
mutation($threadId: ID!) {
  resolveReviewThread(input: { threadId: $threadId }) {
    thread { id isResolved }
  }
}' -f threadId="$THREAD_ID"
```

- Thread IDs use the `PRRT_` prefix (GraphQL only; no REST equivalent).
- Idempotent — safe to call on already-resolved threads.

## Mutation: Reply to a Thread

Reply to a false-positive inline finding before resolving it (`SKILL.md` Principle 3). Write the reply to a file so the shell never expands its content:

```bash
THREAD_ID="PRRT_kwDOxxxxxxxxx"
REPLY_FILE=reply.md   # starts with "@coderabbitai", states reason and evidence

gh api graphql -f query='
mutation($threadId: ID!, $body: String!) {
  addPullRequestReviewThreadReply(input: { pullRequestReviewThreadId: $threadId, body: $body }) {
    comment { url }
  }
}' -f threadId="$THREAD_ID" -F body=@"$REPLY_FILE"
```

- Line-level replies attach CodeRabbit learnings to the exact file and context.
- Post the reply first, then resolve the thread.

## Query: Get Review Bodies (Outside-Diff Comments)

Outside-diff findings live in `PullRequestReview.body`, not inline threads or `/issues/{pr}/comments`. Paginate and accept both `coderabbitai` and `coderabbitai[bot]`:

```bash
gh api "repos/$OWNER/$REPO/pulls/$PR_NUMBER/reviews?per_page=100" --paginate \
  --jq '.[]
    | select(.user.login == "coderabbitai" or .user.login == "coderabbitai[bot]")
    | {id, html_url, commit_id, submitted_at, state, body}'
```

Read every returned body including collapsed `<details>` blocks. Treat an API error as a fetch failure, never as an empty review history.

## Check CI Status

```bash
gh pr checks "$PR_NUMBER" --json name,bucket,state
```

Judge checks by `bucket` (`pass`, `fail`, `pending`, `skipping`, `cancel`), never by `gh`'s exit code (which is `0` with `--json` even when a check failed). `scripts/check-ci-status.sh` enforces this gate.

## Check Merge Requirements

```bash
gh pr view "$PR_NUMBER" --json mergeable,mergeStateStatus \
  --jq '{mergeable, mergeStateStatus}'
```
