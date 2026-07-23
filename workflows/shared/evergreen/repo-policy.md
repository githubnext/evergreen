# Evergreen Repo Policy

Installers must fill this file with confirmed repo-specific decisions.

## Merge Gates

- Required checks:
- Non-required checks treated as gates:
- Review requirements:
- CODEOWNERS requirements:
- Unresolved thread policy:
- Draft PR repair policy:
- Draft ready-for-review policy:
- Required labels:
- Active lease label:
- Blocker labels:
- Deployment/environment gates:
- Auto-merge behavior:

## Readiness Controller

- Ready label:
- Controller owns ready label: yes
- Add ready label only when:
- Remove ready label when:
- Current-head SHA policy:
- Failing check policy: dispatch repair when a configured gate is visibly
  failing for the current head SHA, even if other configured checks are still
  missing or skipped.
- Pending check policy:
- Missing/stale check policy: activate CI when evidence is missing or stale,
  then stop so a later reconciliation can classify the resulting checks.
- Branch freshness ready criterion:
- Additional deterministic ready criteria:

## Branch Updates

- Base branch:
- Freshness requirement:
- Branch update policy: controller-owned; the deterministic controller should ask
  GitHub to update the PR branch with an expected head SHA when possible. The
  agent must not run `git merge`, `git rebase`, or include base-branch update
  commits in safe-output patches.
- Rebase or force-push policy:
- Fork PR behavior:

## Trust Model

- Repository visibility:
- Fork PR policy:
- Are PR branch pushers trusted:
- Default trust level:
- Current-head approval policy:
- Authorized `/evergreen` users:
- What invalidates approval:

## Event Fast Paths

- `pull_request` activity types:
- Default-branch `push` policy:
- `workflow_run` policy:
- Review event policy:
- Deployment event policy:
- Slash-command policy:
- Schedule interval:

## CI/CD Activation

- Workflows/checks Evergreen may rerun:
- Workflows/checks Evergreen may dispatch:
- Stale check policy: activate stale CI once per current head; do not rerun green
  checks or re-trigger an already in-progress run.
- Missing check policy:
- Empty commit policy:
- Token policy:

## Repair Policy

- Allowed edits:
- Protected files:
- High-risk file policy:
- Gate-clearing policy:
  - Prioritize structural blockers before warning churn that cannot make the
    gate pass.
- Deterministic commands:
- CI/lint diagnosis policy:
- Generated file policy:
- Signed commit policy:

## Review Policy

- Reviewer request policy:
- Review thread policy:
- Human-needed cases:
- Comment style:

## Skills

- Runtime Evergreen skill pins:
- Existing repo skills to reuse:
- Additional repo skills:
- Skills not to use:

## Quotas

- Per-PR AIC/token/cost budget:
- Max runs:
- Max repeated attempts per failure signature:
- Wall-clock limit:
- Exhaustion behavior:

## Discovered Repo Context

- Agent guidance:
- Existing workflow conventions:
- Last 50 closed PR process scan:
- Uncertainties:
