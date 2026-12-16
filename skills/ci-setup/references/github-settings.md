# GitHub Settings

Consult only when the user asks for full setup or GitHub-side verification.

## Inspect

```bash
gh repo view --json nameWithOwner,defaultBranchRef
gh api repos/OWNER/REPO/actions/permissions/workflow --jq '{default_workflow_permissions, can_approve_pull_request_reviews}'
gh api repos/OWNER/REPO/actions/permissions --jq '{enabled, allowed_actions}'
gh api repos/OWNER/REPO --jq '{default_branch, security_and_analysis}'
gh api repos/OWNER/REPO/rulesets --jq '.[] | {id, name, enforcement, target}'
gh api repos/OWNER/REPO/branches/main/protection --jq '{required_status_checks, required_pull_request_reviews, enforce_admins}'
```

## Desired State

- Actions enabled.
- Default workflow permissions: `read` (`can_approve_pull_request_reviews: false`).
- Secret scanning and push protection: enabled (when supported by repo visibility/plan).
- Dependabot vulnerability alerts and automated security fixes: enabled.
- Default branch protected (via rulesets or classic branch protection).
- Required status checks match the target repo's actual CI and security job names (e.g. `Lint`, `Test`, `TypeCheck`, `Build`, `CodeQL`, `Dependency Review`).

## Update Commands

Set default workflow permissions to read-only:

```bash
gh api --method PUT repos/OWNER/REPO/actions/permissions/workflow \
  -f default_workflow_permissions=read \
  -F can_approve_pull_request_reviews=false
```

Enable vulnerability alerts and Dependabot security updates:

```bash
gh api --method PUT repos/OWNER/REPO/vulnerability-alerts
gh api --method PUT repos/OWNER/REPO/automated-security-fixes
```

Re-run the inspect commands after making updates to verify state.

## Caution

- Branch protection, secret scanning, and CodeQL APIs can fail on private free-plan repos or missing admin permissions; report the exact limitation rather than failing silently.
- Inspect rulesets before editing classic branch protection so you do not create conflicting rules.
- Preserve existing required status checks unless the user explicitly asks to remove them.
