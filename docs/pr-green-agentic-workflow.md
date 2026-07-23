# Skills-Oriented PR Green Workflow

This document turns the messy notes into a concrete design for an agentic workflow that keeps pull requests green and mergeable using GitHub Agentic Workflows.

The core decision: this is a skills-oriented PR loop with a deterministic readiness controller in front of the agent. Evergreen is not a code reviewer and is not concerned with general PR comments. The controller evaluates configured merge gates from GitHub state; the orchestrator behaves like a senior engineer focused on removing the blockers the controller found.

Core v1 blockers:

- CI/check gates are failing, missing, stale, or blocked.
- The PR branch has conflicts with `main`.
- The PR branch is not up to date with `main`, when the repo requires freshness.
- Anything else the installer configures as a real mergeability gate.

## Design Principles

1. Human control comes first. A developer marks "this PR is Evergreen's to make mergeable" with the persistent `evergreen` label.
2. Deterministic readiness comes before agentic work. A non-agentic controller decides whether the PR is ready, waiting, stale, missing CI, failing, blocked, or out of scope.
3. Skills are the unit of mergeability behavior. The orchestrator decides mandatory and conditional skills per PR.
4. Deterministic state transitions beat implicit behavior. Quota resets, label transitions, CI trigger decisions, and readiness changes should be explicit and reproducible.
5. The orchestrator owns repair ordering. Skills produce evidence; the orchestrator decides how to repair or escalate, but only the readiness controller may add or remove `evergreen-ready`.
6. Memory is part of the product. The workflow learns repo gates, recurring failures, merge-blocking human feedback patterns, and accepted fixes.
7. Start narrow, then scale. Begin as a drop-in workflow, then customize one PR at a time, then roll out to all PRs.
8. Skip Copilot Coding Agent as the default execution path. Use gh-aw safe outputs, imported skills, and constrained PR branch pushes instead.

## Rollout Stages

```mermaid
flowchart LR
    s1["Step 1: drop-in workflow"] --> s2["Step 2: customize for one PR"]
    s2 --> s3["Step 3: customize for all PRs"]

    s1 --> s1a["Persistent evergreen label"]
    s1 --> s1b["No auto-merge"]
    s1 --> s1c["Push fixes, update branches, activate CI/CD"]

    s2 --> s2a["Repo memory learns gates"]
    s2 --> s2b["Repo policy and memory tuned"]
    s2 --> s2c["CI repair and merge-blocker skills"]

    s3 --> s3a["Scheduled queue"]
    s3 --> s3b["Priority policy"]
    s3 --> s3c["Velocity and outcome metrics"]
```

## End-to-End Loop

```mermaid
flowchart TD
    trigger{"Workflow event"}
    trigger --> label["Pull request label or update"]
    trigger --> schedule["Scheduled scan of evergreen PRs"]
    trigger --> prupdate["Default branch, CI, review, or deployment update"]

    label --> trampoline["jobs.preflight deterministic gate"]
    prupdate --> trampoline
    trampoline --> readyctl["Deterministic readiness controller"]
    schedule --> queue["Find labeled PRs"]
    queue --> readyctl

    readyctl --> ready{"Configured gates pass for current head?"}
    ready -->|Yes| readylabel["Add evergreen-ready if missing"]
    ready -->|No| clearlabel["Remove evergreen-ready if present"]
    clearlabel --> state{"Deterministic state"}
    state -->|Pending CI| wait["Wait"]
    state -->|Missing/stale CI| workflows["Activate / rerun CI/CD"]
    state -->|Needs base update| updatebranch["Controller updates PR branch"]
    state -->|Failing gate| intake["PR intake"]

    intake --> evidence["Gather evidence"]
    evidence --> plan["Orchestrator chooses skills"]
    plan --> deterministic["Run deterministic fixes first"]
    deterministic --> skills["Run selected repair skills"]
    skills --> act{"Safe action needed?"}

    act -->|No| report["Post status / notes"]
    act -->|Yes| safeoutputs["Safe outputs"]
    safeoutputs --> push["Push to PR branch"]
    safeoutputs --> workflows
    safeoutputs --> comments["Status comments"]
    safeoutputs --> labels["Add/remove non-ready state labels"]

    push --> ci["CI re-runs or is explicitly kicked"]
    updatebranch --> ci
    workflows --> ci
    ci --> readyctl
    comments --> readyctl
    labels --> memory["Update memory and metrics"]
    report --> memory
    readylabel --> memory
    state -->|Blocked| blocked["Comment with blocker and next action"]
    state -->|Needs human| human["Ask reviewer / author"]
```

## Skill Orchestrator Loop

The orchestrator should think like a senior engineer reading a PR:

```mermaid
flowchart TD
    start["Controller found a failing repairable gate"] --> collect["Collect PR diff, comments, CI, labels, files, history"]
    collect --> mandatory["Run mandatory skills"]
    mandatory --> risk{"Risk profile changed?"}
    risk -->|Yes| conditional["Select conditional skills"]
    risk -->|No| repair{"Any failing gate?"}
    conditional --> repair
    repair -->|Yes| fix["Plan smallest safe fix"]
    repair -->|No| summarize["Reviewer summary"]
    fix --> deterministic["Prefer deterministic commands and repo scripts"]
    deterministic --> rerun["Re-evaluate gates"]
    rerun --> summarize
    summarize --> stop{"Blocked, continue, or recheck?"}
    stop -->|Recheck| ready["Return to readiness controller"]
    stop -->|Blocked| blocked["Blocker comment"]
    stop -->|Continue| collect
```

## Mandatory Skills

These run on every PR pass.

Mandatory skills should produce an outcome every pass. If a skill does not apply, that is a successful `not_applicable` result, not a skipped skill.

| Skill | Purpose | Output |
| --- | --- | --- |
| `pr-intake` | Read PR title, body, draft state, labels, changed files, author comments, reviewer comments, CI state. | PR fact sheet. |
| `repo-memory-reader` | Load repo gates, conventions, flaky checks, accepted prior fixes. | Repo-specific constraints. |
| `diff-risk-map` | Classify changed files by surface area and risk. | Risk profile and skill routing hints. |
| `ci-run-deduper` | Collapse duplicate check runs for the same head, workflow, and job into one logical gate. | Logical CI gate list. |
| `ci-gate-evaluator` | Identify failing, pending, skipped, stale, or missing checks. | Gate status with next action. |
| `ci-log-parser` | Extract normalized failure signatures from check logs. | Failure signature and likely repair class. |
| `merge-blocker-comment-reader` | Read human comments only to identify comments that map to actual merge blockers or configured gates. Ignore non-blocking suggestions. | Human-raised blocker map. |
| `deterministic-repair` | Run known scripts and commands before agentic edits. | Patch plan or no-op. |
| `safe-output-verifier` | Verify comments, labels, reviews, branch pushes, and PR updates actually landed before reporting success. | Verified side-effect state. |
| `attempt-memory-writer` | Record semantic attempts, failure signatures, safe-output outcomes, and next action. | Structured memory update. |
| `merge-gate-reporter` | Summarize deterministic gate evidence and whether repair, waiting, or human escalation is appropriate. It does not own `evergreen-ready`. | Merge-readiness report. |

## Conditional Skills

These run only when the risk map, CI state, configured gates, or human comments show they are needed to remove a mergeability blocker.

| Skill | When to run |
| --- | --- |
| `security-gate-repair` | A security scan, secret scan, dependency alert, or configured security gate blocks mergeability. |
| `api-contract-gate-repair` | A contract/schema/API compatibility check blocks mergeability. |
| `data-migration-gate-repair` | Migration, persistence, cache, or data validation checks block mergeability. |
| `frontend-e2e-repair` | UI, accessibility, visual, or Playwright checks block mergeability. |
| `performance-gate-repair` | Benchmark, performance, runtime, or memory checks block mergeability. |
| `infra-ci-repair` | GitHub Actions, runners, workflow permissions, build scripts, deployment, or CI failures block mergeability. |
| `docs-release-gate-repair` | Docs, changelog, release-note, or generated-doc checks block mergeability. |
| `dependency-gate-repair` | Package manager, lockfile, dependency, license, or supply-chain gates block mergeability. |
| `lint-policy-review` | Lint failures that look like repo policy/config questions rather than local code mistakes. |
| `playground-e2e-diagnoser` | Playwright/browser failures, disabled controls, runtime initialization failures, screenshots, console errors, network failures. |
| `autoloop-coordinator` | Autoloop-authored PRs, paused programs, giant generated PRs, or feature iteration after CI failure. |

Run expensive conditional skills only after cheaper deterministic checks, log parsing, and risk mapping show they are needed whenever possible.

Do not require a universal output schema for all skills. Evergreen must be able to use existing repo skills and included skills with varied output styles. Vendored base skills may develop shared conventions over time, but v1 should let each skill use the shape that fits its job.

## Lessons From PR #323

The `githubnext/tsb#323` case study is now our main broad-loop regression fixture for this design. A separate readiness-label regression adds another invariant: Evergreen must not mark a PR ready before CI has passed on the final current head, and stale readiness must be removed deterministically.

1. A failed safe-output push must not produce a success-shaped comment.
2. Empty CI-trigger commits must not reset the semantic attempt counter.
3. Duplicate `push` and `pull_request` check runs for one head must be summarized as one logical gate.
4. Formatting and lint failures should route through deterministic repair before agentic edits.
5. E2E timeouts should not be called flakes without page, console, screenshot, and network evidence.
6. Giant Autoloop PRs need a coordinator contract: pause feature iteration while Evergreen repairs gates, then unpause only after verified green evidence.
7. "GitHub says mergeable" is not the same as ready for review or merge-ready.
8. `evergreen-ready` must be controlled by deterministic current-head gate evaluation, not by agent confidence after a push.

## Labels

For v1, `evergreen` is the single work opt-in switch. If a PR has this label,
Evergreen is allowed to do its work: push fixes to the PR branch, ask the
controller to update the branch from the base branch, trigger or rerun
workflows, edit high-risk files unless install-time policy forbids them, update
state labels, and keep monitoring until the PR is ready or its per-PR quota is
exhausted.

Default labels:

| Label | Type | Meaning |
| --- | --- | --- |
| `evergreen` | Persistent eligibility and permission | Evergreen should actively work this PR until ready or exhausted. |
| `evergreen-ready` | Persistent state | The deterministic readiness controller confirmed configured merge gates are satisfied for the current PR head. Keep `evergreen` on so monitoring continues. |
| `evergreen_active` | Controller lease | A run is currently working this PR. Preflight owns the label and cleanup removes it when the run finishes. |
| `evergreen-blocked` | Persistent state | Evergreen found a blocker but may still keep looking for useful work in later runs. |
| `evergreen-human-needed` | Persistent state | A human decision, credential, review policy, or protected-edit decision is needed. Keep `evergreen` on. |
| `evergreen-exhausted` | Terminal state | Evergreen hit the configured per-PR quota. Remove `evergreen`; a human may reapply it for a fresh quota. |

Optional install-time labels:

| Label | When to add |
| --- | --- |
| `priority/p0`, `priority/p1`, `priority/p2` | If the team already uses labels to prioritize Evergreen-labeled PRs. |
| `gate/ci-failing`, `gate/review-required`, `gate/conflict`, `gate/needs-author` | If the team wants more granular gate labels in addition to Evergreen state labels. |

All label names should be inferred from existing repo practice and confirmed during install. The defaults above are the starting point, not a universal rule.

`evergreen-ready` is current-state only and controller-owned. Evergreen should remove it when a new commit arrives, the base branch changes in a way that requires rechecking, a gate becomes stale/failing, or repo memory learns a new required gate. The label must be earned again after validation on the current head SHA.

`evergreen-blocked` and `evergreen-human-needed` are also current-state labels. Evergreen should remove them automatically once it observes that the blocker or human-needed condition is gone.

`evergreen-exhausted` remains until a human removes it or reapplies `evergreen` to start a fresh quota. When `evergreen` is reapplied after exhaustion, Evergreen should remove `evergreen-exhausted` and reset the per-PR quota while preserving historical memory. New human commits do not reset quota by themselves.

Evergreen should update labels only when the underlying state changes. Do not use labels as a run log.

## Slash Commands

For v1, the workflow should run only on PRs labeled `evergreen`. Slash commands can be installed later for diagnostics or, in public/untrusted repositories, as a trusted-user approval for the current PR head SHA. They should not bypass the label gate.

| Command | Purpose |
| --- | --- |
| `/evergreen` or `/pr-green` | Run the orchestrator on this PR now, or approve the current head SHA when repo policy requires trusted activation. |
| `/pr-gates` | Explain current merge gates without editing. |
| `/pr-fix-ci` | Focus on failing CI only. |
| `/pr-snooze 3d` | Stop scheduled work for a period. |
| `/pr-ignore` | Apply `agent/ignore`. |

## Scheduling And Concurrency

```mermaid
sequenceDiagram
    participant S as Schedule
    participant O as Orchestrator
    participant Q as PR Queue
    participant W as Worker Skills
    participant G as GitHub
    participant M as Memory

    S->>O: Run on fuzzy schedule
    O->>M: Load budget, queue, gates, repo history
    O->>Q: Select next eligible PR
    Q-->>O: One PR or empty queue
    O->>W: Run selected skills
    W-->>O: Evidence, patch plan, comments
    O->>G: Safe outputs only
    G-->>O: CI/check/review state
    O->>M: Record outcome, cost, duration, blockers
```

Every PR labeled `evergreen` is in play. v1 does not need a strict repo-wide queue; it may work on multiple labeled PRs concurrently when the workflow platform allows it. It still needs per-PR concurrency so two Evergreen runs do not push conflicting changes to the same branch. Manual `workflow_dispatch` runs for a PR must use the PR input in the concurrency group before falling back to the default branch ref, otherwise they can be cancelled by scheduled reconciliation runs on `main`.

Before the model can run, the workflow must deterministically check out the selected PR head onto a local branch and verify it still matches the preflight head SHA. This is not just prompt guidance: if Evergreen cannot put the workspace on the selected PR branch, it must fail closed instead of allowing the agent to edit a default-branch checkout.

If a scheduled run only observes a PR, it should not restart CI. If it pushes a fix to a branch, normal `push` and `pull_request` automation should run when the repo permits it. If the default token cannot trigger the needed CI/CD, the installer should configure an optional `EVERGREEN_GITHUB_TOKEN` path and make clear when it will be used.

## Trigger Safety

Do not use `pull_request_target` as the default v1 trigger path. It gives the workflow the base repository's privileged context while reacting to PR activity, which is too easy to misuse for a workflow whose job includes inspecting and repairing PR branches. Do not put ordinary `pull_request` triggers directly on the gh-aw agentic workflow by default either; gh-aw activation performs confused-deputy checks before the agent can skip, so bot-authored or indirectly triggered PR events can be blocked.

V1 should use this trigger topology:

1. One agentic workflow source, `.github/workflows/evergreen.md`, declares `schedule` and `workflow_dispatch` by default, plus any explicitly configured trusted CI/review/deployment/default-branch events.
2. A custom `jobs.preflight` job runs before the agentic body.
3. `jobs.preflight` performs only deterministic checks: PR has `evergreen`, PR is open, quota is not exhausted, the event can affect a configured gate, and the repo trust policy allows this event to start work for the current head SHA.
4. `jobs.preflight` must not check out PR code, run PR code, download artifacts from untrusted workflows, or build agent prompts from untrusted event content. It only emits PR number, head SHA, state, and reason as job outputs.
5. A top-level workflow `if` gates the agentic body on the preflight output.
6. The agentic workflow re-validates the current PR state before acting.

Agentic workflow events:

| Event | Why it matters |
| --- | --- |
| `schedule` | Reconciliation fallback for labeled PRs. |
| `workflow_dispatch` | Trusted manual activation for a specific PR/head SHA. |
| `workflow_run: completed` | Optional. CI/test gate state may have changed; installers must list exact workflow names. |

Optional fast paths include default-branch `push`, `pull_request_review`, `pull_request_review_thread`, `deployment_status`, and authorized slash-command comments when the user configures those as mergeability gates or trusted activation paths. If a repo needs immediate PR-event readiness updates, use a separate deterministic non-agentic controller for events such as `pull_request: labeled`, `synchronize`, `reopened`, and `ready_for_review`; that controller must not check out or execute PR code.

This keeps untrusted PR event context out of direct agent prompt construction, avoids privileged PR-event execution, and still lets Evergreen react quickly to labeled PR updates. The scheduled scan remains the fallback if a fast-path event is skipped, unavailable, or intentionally read-only for fork PRs.

## CI Policy

1. `evergreen` is the permission to push fixes, request controller-owned branch updates, and activate CI/CD for that PR.
2. Use `GITHUB_TOKEN` wherever possible because it is a short-lived workflow token.
3. Configure `EVERGREEN_GITHUB_TOKEN` only when required for operations the default token cannot trigger, such as PAT-authored pushes or workflow dispatch in repos whose CI ignores default-token writes.
4. The installer should detect likely token needs, recommend PAT-backed pushes when CI requires them, and help set the secret from environment or `.env` when possible.
5. Scheduled observation should not rerun CI just because the schedule fired.
6. Failing, missing, stale, or blocked CI should be activated through the configured repo policy. Prefer workflow dispatch, check rerun, and API-triggered paths before mutating the PR branch. Do not rerun green checks.
7. Empty CI trigger commits are allowed as a last resort when the repo requires a push event, but they must be marked as trigger-only and excluded from semantic attempt accounting.
8. Evergreen may begin diagnosing and fixing as soon as any configured gate fails. It does not need to wait for unrelated pending checks to finish.
9. Evaluate check results only for the current PR head SHA. Ignore stale results from older SHAs.
10. Flaky CI should be recorded in repo memory and rerun only after evidence supports a flake classification.

## Merge Gates

The workflow should not declare a PR mergeable until these gates are known:

| Gate | Required for |
| --- | --- |
| PR is not draft | Ready/merge-ready, when repo policy says drafts cannot be mergeable. Draft repair permission is separate; do not treat this gate as a reason to skip fixing draft PR CI/lint. |
| Required checks pass | Merge-ready. |
| Non-required checks pass | Only when installer inference, repo memory, or user guidance says they matter for mergeability. |
| Branch is mergeable and conflict-free | Merge-ready. |
| Review decision is not changes requested | Merge-ready. |
| Required approvals are present | Merge-ready, if repo policy uses approvals. |
| Unresolved review threads are zero | Merge-ready. |
| Required labels are present | Merge-ready, if team uses labels. |
| Blocker labels are absent | Ready/merge-ready. |
| CODEOWNERS or team reviewers have acted | Merge-ready, if configured. |
| Docs/release notes updated when needed | Only when configured as a real merge gate. Prefer gates represented by existing CI/checks. |

Evergreen should not directly merge PRs in v1. If GitHub auto-merge is enabled, Evergreen may indirectly cause a merge by making the PR satisfy configured gates; the installer must clarify this behavior.

Evergreen mostly exists to satisfy existing CI/CD and merge gates. It should not invent shadow gates that are stricter than the repository's real merge process unless the user explicitly configures them.

## Memory Model

```mermaid
flowchart LR
    run["Workflow run"] --> read["Read memory"]
    read --> skills["Skills use repo conventions and history"]
    skills --> write["Write observations"]
    write --> repo["Repo memory branch"]
    write --> comment["PR comment memory"]
    repo --> next["Next run"]
    comment --> next
```

Use repo memory for durable, cross-PR knowledge:

| File | Purpose |
| --- | --- |
| `gates.json` | Detected merge gates and branch protection expectations. |
| `labels.json` | Team label taxonomy and meanings. |
| `ci-signatures.jsonl` | Failing checks, flaky patterns, known reusable fixes, rerun policy. |
| `review-patterns.jsonl` | Common reviewer requests and accepted responses. |
| `skill-outcomes.jsonl` | Which skills produced useful outcomes. |
| `velocity.jsonl` | Time-to-green, time-to-review, time-to-merge metrics. |

Evergreen is responsible for managing its own memory. Memory is not a run log. It should store things that need to be remembered because they influence future behavior: discovered repo behavior, CI signatures, accepted fixes when reusable, skill outcomes, merge-gate observations, and human feedback that changes future decisions. Human comments and reviews are data, not just conversational context, but only future-useful summaries or derived facts should be saved. Memory writes should be small, structured, and source-aware so later runs can distinguish observed facts from inferred preferences.

V1 does not need an aggressive memory retention policy. Keep memory indefinitely by default and revisit cleanup once real repositories show what grows stale or noisy.

Use PR comment memory for iterative state attached to one PR:

| State | Purpose |
| --- | --- |
| Current blockers | Avoid repeating stale comments. |
| Attempts to avoid | Record failed or rejected fixes only when they mean "do not try this again." |
| Human-raised blockers | Track which merge-blocking human comments have been addressed. |
| Gate history | Show what changed since last pass. |

## Metrics

Measure velocity and quality without collapsing everything into one magic score.

| Metric | Why it matters |
| --- | --- |
| Time from label to first action | Agent responsiveness. |
| Time to green | CI repair velocity. |
| Time to evergreen-ready | Mergeability-loop velocity. |
| Time to merge after ready | Human/process bottleneck. |
| Runs per accepted outcome | Efficiency. |
| AIC per accepted outcome | Cost discipline. |
| Percentage deterministic fixes | Whether the agent is doing cheap work first. |
| CI reruns per PR | Flake and waste signal. |
| Merge-blocking review comments resolved | Whether the loop is clearing human-raised blockers. |
| Reopened or reverted PRs | Quality regression signal. |

## Installer Questions

The installer prompt should encode how a team does PR review. For each question, the installing agent should first infer the likely answer from repo evidence, then confirm with the user. Evidence includes agent guidance files, existing skills, existing workflows, branch protection and repository settings, auto-merge settings, and the last 50 closed PRs by default, including both merged and closed-unmerged PRs. Open PRs should not be used for installer process inference because they may still be in flux. The closed-PR scan should stay process-level: PR body, description, labels, timeline events, reviews, checks, merge/close outcomes, and agent/skill mentions. Do not inspect PR diffs or commit contents during installation unless the user asks.

1. Confirm that `evergreen` is the label that opts a PR into full Evergreen work.
2. Confirm the repository trust model: private/internal or public, whether fork PRs are accepted, whether anyone who can push to a PR branch should be treated as trusted, and whether public/fork PRs require a trusted `/evergreen` command or manual dispatch for the current head SHA before Evergreen checks out or runs PR code.
3. Which event fast paths should Evergreen enable because they can invalidate configured gates: PR label changes, PR head updates, default-branch pushes, completed CI workflows, review events, review-thread events, deployment status, slash commands, and schedule?
4. Which state labels should Evergreen create or use: `evergreen-ready`, `evergreen-blocked`, `evergreen-human-needed`, `evergreen-exhausted`, and any repo-specific gate labels?
   Create labels automatically through the GitHub API when permissions allow; otherwise document exact labels for the user to create.
5. What does "ready to merge" mean in this repo: CI, approvals, CODEOWNERS, labels, unresolved threads, draft state, docs, deployments, security scans, or other gates?
   Deployment/environment gates should be inferred from checks and PR history, surfaced to the user with evidence, and treated as required only according to the user's install-time guidance.
   Non-required checks that appear important should also be surfaced with evidence and confirmed before treating them as gates.
6. Does GitHub auto-merge run when gates pass, and should Evergreen warn that making a PR mergeable may indirectly merge it?
7. Should Evergreen repair labeled draft PRs? Recommend allowing this when the repo has agent-created or automation-created draft PRs; otherwise Evergreen may no-op on agent work and leave CI/lint failures unfixed.
8. Should Evergreen ever mark draft PRs ready for review when gates pass? Keep this separate from draft repair permission.
9. Should Evergreen request or re-request reviewers when the PR becomes ready?
10. Should Evergreen resolve review threads itself or only comment that it believes they are addressed?
11. Should Evergreen keep PR branches fresh by asking GitHub to update the PR branch from the base branch, or does the repo prefer another branch update strategy?
   Force-push is disabled by default. Infer whether the repo routinely uses force-push/rebase from closed PR events, then ask before enabling it.
12. Which CI/CD workflows should Evergreen activate, rerun, or dispatch when checks are stale, missing, or blocked?
   If environment or deployment approvals are part of the gate, should Evergreen approve or bypass them when the configured token has permission, or leave them human-owned?
13. Does the repo need `EVERGREEN_GITHUB_TOKEN` for PAT-backed pushes or workflow activation, or can `GITHUB_TOKEN` handle the needed actions?
    If the user tells the installer where to find the token, the installer may set the repository secret when permissions allow, but it must ask for final confirmation before writing the secret. Otherwise, instruct the user how to add it manually.
14. Are signed commits required, and what token or app identity should satisfy that policy?
15. What are the per-PR quotas: max runs, max attempts per failure signature, max AIC/tokens/cost, and max wall-clock duration?
16. Which files are forbidden or require human confirmation before edit, if any?
17. Which existing workflows, test commands, linters, formatters, and deploy checks should Evergreen trust?
18. Which existing repo skills or agent guidance should Evergreen load, and did the last 50 PRs reveal any process-specific review norms?

## Default Configuration Decisions

| Area | Default |
| --- | --- |
| Billing | Copilot engine with organization billing when the org policy supports it. |
| Trigger | Only PRs labeled `evergreen` are in scope. |
| Scope | Every labeled PR is eligible; enforce per-PR concurrency, not necessarily a repo-wide queue. |
| Writes | `evergreen` permits PR branch pushes, controller-owned branch updates, CI/CD activation, comments, labels, and high-risk edits unless install-time policy restricts them. |
| Merge | Evergreen does not directly merge PRs in v1. If repo auto-merge is enabled, making the PR mergeable may allow GitHub to merge it. |
| CI kicking | Use `GITHUB_TOKEN` where possible; configure optional `EVERGREEN_GITHUB_TOKEN`/`GH_AW_CI_TRIGGER_TOKEN` only for the rerun, dispatch, or push command that needs PAT/App identity. |
| Runtime/tooling | Default to a 60-minute run budget and enough diagnostic tool access to read full CI logs, inspect diffs/history, and run targeted repo-native lint/typecheck/test commands. |
| Memory | gh-aw repo-memory on a memory branch, with global repo memory and per-PR memory. |
| Skills | Imported skills for reusable rubrics and repair behavior. |
| Budget | Per-PR quotas only in v1. On exhaustion, remove `evergreen`, add `evergreen-exhausted`, and leave a terse comment. |

Evergreen should never write directly to the base branch. Its sole work object is the pull request: PR branch commits, PR labels/comments/reviews, check/workflow activation, and PR-scoped state. Fork PRs are eligible when labeled `evergreen`; Evergreen should attempt to work on them, then degrade gracefully to comments, labels, or `evergreen-human-needed` if repository permissions prevent branch pushes or workflow activation. It should not open replacement branches or replacement PRs for fork PRs in v1.

Force-push is disabled by default. V1 should prefer normal repair commits and
controller-owned branch updates through the platform update-branch path. The
agent must not run `git merge`, run `git rebase`, or bundle base-branch update
commits into safe-output patches. The installer may enable force-push only after
inferring the repo's branch-update practice and confirming with the user.
Evergreen should not squash or amend its own in-run commits before pushing in
v1; push the commit sequence it produced.

Commit messages should use the token's natural author identity and Evergreen-specific subjects. Include an `[evergreen]` marker in the body. Recommended shape:

```text
evergreen: repair lint failures

[evergreen]
Run: <workflow-run-url-or-id>
PR: #123
Skills: ci-log-parser, deterministic-repair, safe-output-verifier
Gates: Test & Lint
```

Empty trigger commits, when required as a last resort, should use `evergreen: trigger CI`.

## Installed File Layout

Evergreen should follow existing GitHub Agentic Workflows conventions instead of inventing a new top-level layout.

Default installed files in a consuming repository:

| Path | Purpose |
| --- | --- |
| `.github/workflows/evergreen.md` | The source agentic workflow: event triggers, deterministic preflight job, permissions, tools, safe outputs, orchestrator prompt, imports, inline agents, and lightweight inline skills. |
| `.github/workflows/evergreen.lock.yml` | The compiled GitHub Actions workflow produced by `gh aw compile`. Commit it with the source workflow. |
| `.github/workflows/shared/skills/*.md` | Vendored generic skills imported by `evergreen.md`: PR intake, CI log parsing, deterministic repair, review-thread analysis, E2E diagnosis, and other reusable abilities. These skills should not mention Evergreen or depend on Evergreen-specific state. |
| `.github/workflows/shared/evergreen/*.md` | Evergreen-specific shared workflow components: orchestrator policy, installer-generated repo policy, safe-output policy, token setup, CI activation helpers, state labels, quota behavior, and report templates. |
| `.github/agents/evergreen.md` | Optional. Use only if the installed Evergreen persona/instructions become large enough to share as a dedicated agent file. The workflow may import at most one agent file. |
| `.github/skills/**` | Existing repo-scoped Copilot Chat skills. The installer should discover and read these when learning repo conventions, but Evergreen should not use this as the main runtime layout for workflow skills. |
| `.github/aw/imports/**` | Compiler-managed cache for remote imports. Do not hand-edit. |

Do not create an extra installation summary file in v1. The install PR should contain the workflow source, compiled workflow, vendored generic skills, and Evergreen shared policy/components.

The installer should create the installation PR automatically after writing and compiling the workflow files, when repository permissions allow. If it cannot create the PR, it should leave clear next steps.

Any change to agentic workflow source must run the compiler before completion. The installer and future update flows must always run `gh aw compile` and include the updated `.lock.yml` in the PR.

Evergreen should avoid editing its own installed workflow files in unrelated PRs. If the labeled PR is itself about Evergreen, agentic workflows, skills, or workflow configuration, then Evergreen may edit those files as part of making that PR mergeable, and must run the compiler for workflow changes.

The installer may label the installation PR with `evergreen` as a best-effort smoke test if the user agrees. Do not rely on this as the required validation path: newly added workflow files and token-created PR events can have platform restrictions before the workflow exists on the default branch. The real acceptance test is a real labeled PR after the installation PR merges. Do not create a synthetic test PR in v1.

Recommended source layout in `githubnext/evergreen`:

| Path | Purpose |
| --- | --- |
| `INSTALL.md` | Copy-paste installer prompt and interview protocol. |
| `workflows/evergreen.md` | Base workflow template to copy/adapt and compile. |
| `workflows/evergreen.lock.yml` | Compiled lockfile for the source template. Regenerate with `gh aw compile --dir workflows`. |
| `workflows/shared/skills/*.md` | Generic reusable skills imported by the workflow and vendored into `.github/workflows/shared/skills/`. |
| `workflows/shared/evergreen/*.md` | Evergreen-specific shared gh-aw components, including the repo-policy template file. |
| `docs/**` | Product docs, case studies, and ADRs for Evergreen itself. |

Installation should vendor `workflows/shared/skills/` into `.github/workflows/shared/skills/` and `workflows/shared/evergreen/` into `.github/workflows/shared/evergreen/` by default. This makes the install PR self-contained and lets the team review exactly what the workflow will run. Remote imports from `githubnext/evergreen` can come later as an upgrade path, but v1 should favor local, reviewable files.

Skills should be independently useful and loosely coupled. A skill such as `ci-log-parser`, `deterministic-repair`, or `merge-blocker-comment-reader` should be generically good at its task, accept evidence from the orchestrator, and return structured findings or actions. It should not know about the `evergreen` label, Evergreen quotas, Evergreen state labels, or Evergreen memory layout unless passed that context explicitly by the workflow.

Existing repo-specific skills should be reused as-is. The installer should discover them from repo guidance, conventional skill locations, and recent PR evidence, then record which ones Evergreen should call. It should not rewrite or adapt those skills during install unless the user asks. If a repo skill later proves ineffective, the orchestrator can record that outcome in memory and recommend a targeted update.

A skill can be marked potentially ineffective when it repeatedly fails on the same issue, produces advice the orchestrator rejects, or receives negative human feedback. Store these signals in `skill-outcomes.jsonl` before proposing skill changes.

The installer should not generate new repo-specific skills by default. It should vendor the generic base skills, reuse existing repo skills, and generate structured repo policy. Create new custom skills only when the user explicitly asks for them.

The installer-generated repo policy should also be markdown, not a separate YAML config file. Use predictable structure so humans can review it and agents can parse it:

| Section | Contents |
| --- | --- |
| `## Merge Gates` | Required CI/CD checks, approvals, CODEOWNERS, labels, threads, docs, deployments, draft repair and ready-for-review policy, auto-merge behavior. |
| `## Branch Updates` | Whether branch freshness is required, how the controller should update PR branches, and any exceptions. |
| `## CI/CD Activation` | Workflows/checks to rerun or dispatch, token policy, stale/missing check behavior. |
| `## Repair Policy` | Allowed edits, forbidden/protected files, high-risk file rules, deterministic commands. |
| `## Review Policy` | Reviewer requests, review thread handling, human-needed cases, comment style. |
| `## Quotas` | Per-PR run, attempt, token/AIC/cost, and wall-clock limits. |
| `## Discovered Repo Context` | Summaries from agent guidance, existing skills, existing workflows, and last-50-PR process scan. |

Quota accounting unit: one continuous application of the `evergreen` label. The quota starts when the label is applied and continues across workflow runs until the PR is ready, the label is removed, or `evergreen-exhausted` is reached. V1 quotas are primarily token/AIC/cost quotas. Cheap deterministic monitoring runs may happen while ready without meaningful quota impact; model usage counts.

The installer should suggest one generous default per-PR quota, enough for a serious repair loop, then let the user choose a different value. V1 should not split analysis and repair budgets.

Installation policy decisions should stay in `repo-policy.md` for v1. Do not create separate ADRs or decision-note files for Evergreen installation choices.

## Testing Plan

Test the workflow in increasingly realistic layers:

1. Compile validation: run `gh aw compile` after `workflows/evergreen.md` is copied to `.github/workflows/evergreen.md` or when validating this source repo with `gh aw compile --dir workflows`.
2. Trigger validation: verify only `evergreen`-labeled PRs are selected by schedule, manual dispatch, and any explicitly configured fast paths or deterministic PR-event controllers.
3. Safe-output validation: verify pushes, labels, comments, reviews, and workflow activations are all checked by `safe-output-verifier` before success is reported.
4. CI fixtures: create PRs for passing CI, failing test, failing lint, flaky check, stale CI, missing CI trigger token, and merge conflict. Confirm Evergreen reads exact failing CI diagnostics before targeted edits, while merge conflicts are classified as blocked without an agent-side merge or rebase.
5. Review fixtures: create PRs with requested changes, unresolved threads, approved review, draft state, and CODEOWNERS review.
6. Memory validation: confirm repo memory updates are small, structured, non-sensitive, and useful on the next run.
7. Budget validation: cap per-PR usage and verify the orchestrator stops before exceeding budget.
8. Outcome validation: track whether comments are acted on, branch fixes merge, and `evergreen-ready` reports are accurate.

## Future Decisions

1. Whether stage 3 should process all `evergreen` PRs equally or add priority lanes.
2. Whether merge automation is ever in scope.
3. Whether memory should remain per repo forever or support a central operations repo later.
4. Which target repos need PAT/App auth to kick CI.
5. Which velocity report format is most useful after the first real installs.
