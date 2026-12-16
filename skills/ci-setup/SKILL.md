---
name: ci-setup
description: Set up or harden GitHub Actions CI for a repository (pnpm workflows, prepare action with Socket Firewall, CodeQL, Dependency Review, Dependabot, CODEOWNERS, SECURITY.md, PR template, package.json validate script, and GitHub security settings). Use when creating CI from scratch, hardening existing workflows, or auditing .github/ security posture.
---

# CI Setup

Set up a secure GitHub Actions CI baseline and harden `.github/` in the target repository. For exploit-focused vulnerability review only, use `gha-security-review`.

## Workflow

1. **Inspect target repo**:
   ```bash
   pwd
   git status --short --branch
   find .github -maxdepth 3 -type f 2>/dev/null | sort
   node ~/.agents/skills/ci-setup/scripts/audit-ci-setup.mjs
   ```
   Read `package.json` to detect package manager, `packageManager` field, workspaces, and existing scripts.
   Done when existing workflows, scripts, and current audit gaps are known.

2. **Add or update `validate` script in `package.json`** (JS/TS repos):
   - Target the subset of `lint`, `test`, `typecheck`, `build` that actually exist in `package.json` (inspect `package.json` and use closest existing script names; keep missing scripts out).
   - For `pnpm >= 12.2.0`:
     ```json
     "validate": "pnpm run \"/^(lint|test|typecheck|build)$/\""
     ```
     (`pnpm run` regex executes concurrently with `--bail` enabled by default, terminating remaining tasks on first failure.)
   - If `packageManager` uses `pnpm < 12.2.0`, either upgrade `packageManager` to `pnpm >= 12.2.0` (with `+sha512...` integrity) or fall back to `npm-run-all2` (`"validate": "run-p lint test typecheck build"`).
   - Done when `validate` runs existing check scripts in parallel and fails fast.

3. **Add `.github/actions/prepare/action.yml`** (pnpm repos):
   - Start from `assets/prepare-action.yml`.
   - Omit `version` on `pnpm/action-setup` so it reads `packageManager` from `package.json` (require `pnpm@<ver>+sha512.<hash>` integrity).
   - Run `pnpm/action-setup` and `actions/setup-node` **before** `SocketDev/action` (`mode: firewall-free`) so Socket Firewall shims wrap `pnpm` without triggering `SFW_SHIM_SHADOWED`.
   - Cache only the pnpm store via `actions/setup-node` `cache: pnpm` (`cache-dependency-path: pnpm-lock.yaml`, plus `pnpm-workspace.yaml` for workspaces). Keep `node_modules` uncached.
   - Install with `pnpm install --frozen-lockfile`.
   - Match `node-version` to the repo's `.node-version` or `engines.node`.
   - For non-pnpm repos, keep the repo's existing package manager instead of switching.
   - Done when `.github/actions/prepare/action.yml` matches the repo's Node/workspace layout and uses pinned SHAs.

4. **Install or harden CI workflows**:
   - **No CI yet (pnpm repo)**: copy `assets/workflows/{lint,test,typecheck,build}.yml` for scripts that exist in `package.json`.
     - Playwright tests: add `pnpm exec playwright install --with-deps chromium` before the test step.
     - Builds needing dummy env vars: follow the repo-local pattern and keep secrets out of caches.
   - **Existing CI**: preserve working job names (branch protection may require them) and harden in place.
   - Apply every workflow invariant below to **all** workflows in `.github/workflows/`:
     - Top-level `permissions: contents: read`; widen permissions only at job level where needed.
     - `concurrency` on every workflow (`cancel-in-progress: true` on CI workflows; `cancel-in-progress: ${{ github.event_name == 'pull_request' }}` on `security.yml`).
     - Pin every remote `uses:` action to a full 40-char commit SHA with the upstream semver tag comment (e.g. `# v7.0.1`). Refresh stale SHAs via:
       `gh api repos/<owner>/<repo>/releases/latest --jq .tag_name`
     - Set `persist-credentials: false` on `actions/checkout` in all read-only jobs.
     - Use `pull_request` (never `pull_request_target` without a reviewed reason and zero fork checkout).
     - Pass secrets via `env:` and reference quoted shell variables in `run:`; keep secret-derived values out of logs and artifacts.
   - Done when every workflow file satisfies all invariants above.

5. **Add `.github/workflows/security.yml`**:
   - Start from `assets/security.yml` (`CodeQL` + `Dependency Review`).
   - Known CVE coverage is handled by `Dependency Review` (PR diffs) and GitHub Dependabot security alerts; malware blocking is handled by Socket Firewall in `prepare`. Omit `pnpm audit` jobs and OpenSSF Scorecard.
   - Adjust CodeQL `languages` for non-JS/TS repos (or explain why omitted).
   - Note: `CodeQL` SARIF upload requires a public repo or GitHub Advanced Security on private repos.
   - Done when `security.yml` is adapted to the repo's languages and plan constraints.

6. **Add repo hygiene files**:
   - Adapt from `assets/` (preserve existing customizations rather than blindly overwriting):
     - `.github/dependabot.yml` (`npm` + `github-actions`, weekly, grouped)
     - `.github/CODEOWNERS` (replace `@OWNER`; cover `.github/`, manifests, lockfiles, `scripts/`, and release config)
     - `.github/pull_request_template.md` (includes `pnpm validate` and security checklist)
     - `SECURITY.md` (report channel, supported versions, response targets, scope)
   - Done when all four hygiene files exist and reflect repo-specific owners and paths.

7. **Configure GitHub-side settings** (only when requested or doing full setup):
   - Read `references/github-settings.md` and apply/verify via `gh api`.

8. **Validate**:
   ```bash
   node ~/.agents/skills/ci-setup/scripts/audit-ci-setup.mjs
   actionlint || pnpm exec actionlint || pnpm dlx actionlint
   git diff --check
   pnpm validate
   ```
   Edit only the target repo and preserve pre-existing user diffs.
   Done when the audit reports zero `HIGH`/`MEDIUM` findings (and zero unexpected `LOW` findings), `actionlint` passes, `git diff --check` is clean, and `pnpm validate` passes.

## Report

Summarize:
- Files added or updated
- Security & CI properties achieved
- Validation commands run and results
- Any remaining GitHub-side/admin settings (e.g. branch protection, Dependabot alerts, private-repo CodeQL limits)
