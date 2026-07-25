# ADR-0001: Skills-Oriented Agentic Workflow for PR Greenkeeping

**Date**: 2026-06-24
**Status**: Accepted
**Deciders**: Evergreen workflow maintainers

## Context

We want an agentic workflow that keeps pull requests green and mergeable. The workflow must handle messy real-world PRs: failing CI, stale branches, merge conflicts, draft state when configured as a gate, unresolved merge-blocking review comments, labels, scheduling, and team-specific merge gates.

GitHub Agentic Workflows gives us markdown-authored workflows, safe outputs, label and slash command triggers, repo/comment memory, inline skills, inline sub-agents, and orchestrator/worker patterns. The question is how to combine those pieces without creating a costly always-on reviewer or handing merge control to an agent too early.

## Decision

We will build the PR greenkeeping workflow as a deterministic readiness
controller plus a skills-oriented repair orchestrator.

The readiness controller is the only component that may add or remove
`evergreen-ready`. It evaluates configured gates against current GitHub state
for the current PR head SHA before any agentic work and again after any
Evergreen push, controller-owned branch update, or CI activation.

The orchestrator is responsible for prioritizing PRs, gathering evidence,
choosing skills, ordering repair work, and deciding whether to act, stop, ask
for help, or return to the readiness controller. Skills are the unit of
mergeability behavior. A diagnosis package runs before edits; the repair
package runs only when current evidence identifies a repairable gate and loads
specialist references on demand.

We will roll out in three stages:

1. Drop-in workflow: the persistent `evergreen` label opts a PR into active repair work.
2. Single-PR customization: tune merge gates, CI activation, repo memory, and review policy against one labeled PR.
3. Repo-wide customization: monitor every `evergreen`-labeled PR, enforce per-PR quotas, measure velocity, and report merge readiness.

## Runtime Skill Packages

- `evergreen-diagnose`: PR intake, memory, diff risk, CI evidence, and
  configured human blockers.
- `evergreen-repair`: deterministic repair plus specialist guidance loaded on
  demand.

The packages are pinned by full commit SHA in workflow frontmatter and
installed at runtime. They are not copied into consuming repositories.

Safe-output verification, attempt memory, and final gate reporting remain
always-on policy.

## Conditional Repair References

- `security-gate-repair`
- `api-contract-gate-repair`
- `data-migration-gate-repair`
- `frontend-e2e-repair`
- `performance-gate-repair`
- `infra-ci-repair`
- `docs-release-gate-repair`
- `dependency-gate-repair`
- `lint-policy-review`
- `playground-e2e-diagnoser`
- `autoloop-coordinator`

## Trigger Policy

The v1 trigger and work opt-in model is one persistent label: `evergreen`. If a
PR has that label, Evergreen may push fixes to the PR branch, ask the
controller to update the branch from the base branch, activate CI/CD, update
non-ready state labels/comments, and keep monitoring until the PR is ready or
its per-PR quota is exhausted. Slash commands can be added later, but they must
not bypass the `evergreen` label gate.

The default install uses a single agentic workflow with a deterministic
preflight job for scheduled reconciliation and manual dispatch. It does not use
`pull_request_target` or ordinary `pull_request` events as the default trigger
path. If immediate PR-event handling is required, use a separate deterministic
controller that does not check out or run PR code.

## Merge Policy

Evergreen does not directly merge pull requests in v1. The deterministic readiness controller may mark a PR as ready once configured gates pass for the current head SHA. If GitHub auto-merge is enabled on the repository or PR, Evergreen may indirectly cause a merge by making the PR mergeable; the installer must detect and explain that behavior.

## CI Policy

Evergreen should use `GITHUB_TOKEN` whenever possible. When the default token cannot trigger the needed workflows or push semantics, the repo may configure `EVERGREEN_GITHUB_TOKEN` as a PAT or GitHub App token. The installer should infer whether this is needed, recommend PAT-backed pushes when CI requires them, and help set the secret when possible.

## Memory Policy

Use repo memory for durable cross-PR knowledge: gates, labels, CI signatures, accepted fixes, review patterns, and velocity metrics. Use PR comment memory for per-PR state: attempted fixes, unresolved blockers, reviewer asks, and gate history.

## Consequences

Positive:

- Keeps the main workflow small while letting skills carry detailed review rubrics.
- Makes ordering explicit and reviewable.
- Allows cheap deterministic work and small-model skills before expensive reasoning.
- Preserves human control through the `evergreen` label, install-time policy, and conservative merge policy.
- Creates a path from one-PR opt-in to repo-wide automation.

Negative:

- Requires careful installer questions so team conventions are captured.
- Needs memory hygiene to avoid stale or misleading learned rules.
- Adds more moving parts than a single prompt-based reviewer.
- Merge readiness can be reported before humans agree with the judgment, so wording must stay evidence-based and tied to configured gates.

## Follow-Up Work

1. Finalize the default Evergreen state labels.
2. Create fixture PRs to test CI failures, draft PRs, requested changes, conflicts, docs-only changes, and architectural changes.
3. Add a dashboard or report for time-to-green, time-to-review, accepted outcomes, and AIC per accepted outcome.
