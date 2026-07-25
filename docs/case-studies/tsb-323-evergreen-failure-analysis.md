# Case Study: Evergreen Failure Analysis for githubnext/tsb#323

**Date analyzed**: 2026-06-24  
**PR**: `githubnext/tsb#323`  
**Branch**: `autoloop/build-tsb-pandas-typescript-migration`  
**Purpose**: Use a real Evergreen run history to harden the skills-oriented PR greenkeeping workflow.

## Executive Read

PR #323 shows the difference between "an agent can occasionally fix CI" and "an agentic workflow reliably keeps PRs green and mergeable."

Evergreen is currently doing useful individual repairs, but the loop is failing as a system. It keeps revisiting a large moving-target PR, spends high budget on repeated attempts, posts many comments, sometimes explains fixes that were not applied, creates CI-trigger commits that reset its own retry accounting, and lacks enough skill decomposition to distinguish mechanical fixes, policy decisions, flaky checks, and product-code defects.

The fix is not a bigger prompt. The fix is an orchestrator that treats PR greenkeeping as a queueing, gate-evaluation, skill-routing, and safe-output-verification problem.

## Snapshot

Observed via GitHub PR/API and check logs on 2026-06-24:

| Field | Value |
| --- | --- |
| State | Open, not draft |
| Base | `main` |
| Head | `autoloop/build-tsb-pandas-typescript-migration` |
| Author | `github-actions[bot]` |
| Commits | 82 |
| Changed files | 87 |
| Diff size | +30,510 / -12 |
| Labels | `automation`, `autoloop` |
| Review state | No reviews, requested review from `mrjf` |
| Mergeability | GitHub reports mergeable |
| Latest failing gates | `Test & Lint`, `Playground E2E (Playwright)` |
| Latest passing gates | `Validate Python Examples` |
| Latest skipped gates | `Build`, `OpenEvolve benchmark` |
| PR comments | 490 total |
| Evergreen comments | 470 |
| Comments containing failed `push_to_pull_request_branch` | 431 |
| Rough commit-message categories | 37 CI-trigger commits, 18 Autoloop commits, 41 Evergreen/fix-like commits |

The comment and commit counts are command-derived and intentionally rough. They are still operationally meaningful: this PR has far more automation chatter than human review signal, and a large fraction of Evergreen output did not correspond to successful code changes.

Evidence used:

- GitHub PR page and timeline for `githubnext/tsb#323`.
- `gh pr view 323 --repo githubnext/tsb --json ...`
- `gh pr checks 323 --repo githubnext/tsb`
- `gh api repos/githubnext/tsb/issues/323/comments --paginate`
- `gh api repos/githubnext/tsb/pulls/323/commits --paginate`
- `gh run view ... --log` for the latest failing `Test & Lint` and `Playground E2E (Playwright)` jobs.
- `.github/workflows/evergreen.md` and `.github/workflows/ci.yml` from `githubnext/tsb`.

## Current Failure Loop

```mermaid
flowchart TD
    autoloop["Autoloop adds another feature iteration"] --> ci["CI runs or needs kicking"]
    ci --> fail["Checks fail"]
    fail --> schedule["Evergreen schedule wakes up"]
    schedule --> select["Pre-flight selects one PR by deterministic order"]
    select --> agent["Large Evergreen prompt diagnoses and patches"]
    agent --> safe["Safe output attempts branch push"]
    safe -->|push succeeds| trigger["Empty CI trigger commit or normal CI"]
    safe -->|push fails| comment["Comment still narrates intended fix"]
    trigger --> ci
    comment --> noise["PR timeline grows; no code changed"]
    noise --> schedule
```

The core pathology is that the loop can generate apparent progress without verified branch progress. Once that happens repeatedly, the PR timeline becomes a poor source of truth and the agent has to reason through its own exhaust.

## What Is Failing

### 1. The work unit is too large for greenkeeping

This PR is a migration batch with 82 commits, 87 files, and over 30k added lines. Evergreen is trying to keep a rolling feature train green after many features have accumulated. That is much harder than keeping a normal PR green because every new Autoloop iteration can invalidate the previous diagnosis.

Design implication: Evergreen should prefer small, bounded PRs. For Autoloop, greenkeeping should become part of the iteration acceptance gate, not a cleanup crew after many iterations have landed in one PR.

Recommended change:

- Add an `autoloop-coordinator` skill.
- Pause feature iteration when CI is failing.
- Resume Autoloop only after Evergreen verifies that the pushed fix landed and required checks are green or pending on the new head.
- Split giant Autoloop programs into smaller PR batches or stacked PRs.

### 2. Safe-output failure is being treated like successful work

The PR history contains hundreds of comments where `push_to_pull_request_branch` failed and "The code changes were not applied", followed by prose describing fixes as though they had been pushed. This is the most important failure mode because it erodes the meaning of every later comment.

Design implication: a write attempt is not an outcome. The orchestrator must verify the side effect before commenting in the voice of completion.

Recommended change:

- Make safe-output verification mandatory workflow policy.
- After any branch push, reload the PR head SHA and confirm the expected commit landed.
- If safe output fails, post only a short failure comment with the failed operation, blocked gate, and next action.
- Suppress "fixed", "pushed", "green", and "should pass" language until the branch state proves it.
- Record safe-output failures in memory as terminal attempt outcomes, not as normal fix attempts.

### 3. CI triggering is mutating the PR and resetting retry state

Evergreen creates empty `ci: trigger checks` / `chore: trigger CI [evergreen]` commits. Those commits change the head SHA, and the current retry policy gives up after 5 attempts on the same SHA. Empty trigger commits can therefore reset the counter without changing the semantic code state.

Design implication: retry accounting must be keyed by failure signature and semantic diff state, not raw head SHA.

Recommended change:

- Track `semantic_head_key`: latest non-trigger commit plus tree hash or patch-id.
- Track `failure_signature`: normalized check name, failing file, failing line, error class, and top stack frame.
- Treat empty CI-trigger commits as invisible for attempt limits.
- Give up on repeated signatures even when head SHA changes.
- Prefer `workflow_dispatch`, check rerun APIs, or a dedicated CI trigger path when possible instead of empty commits.

### 4. The schedule is too aggressive for the gate lifecycle

The current workflow wakes every 5 minutes. The latest CI runs show duplicate push and pull_request runs for the same head. A 5-minute observer is not the same as a 5-minute actor; if every wake can restart or re-comment, the workflow becomes noisy and expensive.

Design implication: scheduled work should wait for stable evidence. It should not act while checks are pending, while a previous Evergreen run is still producing outputs, or while a recent push has not finished CI.

Recommended change:

- Use a queue with per-PR concurrency.
- Process at most one PR per scheduled run in stage 1/2.
- Do not schedule stage-3 repo-wide runs until labels, gates, and budget behavior are validated.
- If the only issue is "CI pending", stop.
- If the only issue is "CI missing", run the deterministic CI-trigger path once, then wait.
- Deduplicate check runs by `head_sha + workflow + job name`, treating push/pull_request twins as one logical gate.

### 5. Prioritization is not human-led enough

The current pre-flight selects candidates deterministically, with no strong human intent gate. PR #323 is labeled only `automation` and `autoloop`, yet Evergreen has spent a lot of attention there. The intended product behavior is "developer puts a label: this is the one to push." The current behavior is closer to "automation keeps finding the loudest broken PR."

Design implication: "ready for Evergreen work" must be explicit, and for v1 that single explicit signal is the persistent `evergreen` label.

Recommended change:

- `evergreen`: persistent opt-in for scheduled observation, branch pushes,
  controller-owned branch updates, CI/CD activation, and configured repair
  work.
- `evergreen-ready`: deterministic controller confirms configured gates are currently satisfied for the current head.
- `evergreen_active`: controller-owned lease while a run is working the PR.
- `evergreen-blocked`: Evergreen found a blocker but may still have other work to do.
- `evergreen-human-needed`: human input is needed.
- `evergreen-exhausted`: per-PR quota is exhausted and `evergreen` has been removed.
- `priority/p0`, `priority/p1`, `priority/p2`: queue ordering.

### 6. The workflow is one big prompt instead of an orchestrator with skills

Evergreen currently has to select the PR, understand gates, read logs, decide if failures are flaky, patch code, update memory, comment, and coordinate Autoloop. That is too many roles for one prompt. The prompt is trying to be senior, but the architecture prevents senior behavior.

Design implication: the orchestrator should own ordering and stop/go decisions; skills should own specialized evidence and repairs.

Diagnosis, repair, and policy capabilities this PR proves we need:

| Capability | Why PR #323 needs it |
| --- | --- |
| `pr-intake` | Capture giant PR facts, review state, labels, branch, diff size, comments, and latest head. |
| `ci-run-deduper` | Collapse push/pull_request duplicate runs into one logical gate. |
| `ci-log-parser` | Extract exact failure signatures instead of hand-wavy "CI failed" summaries. |
| `deterministic-repair` | Apply formatting, organize imports, and safe lint fixes before agentic code changes. |
| `lint-policy-review` | Decide whether a lint failure is a code bug or a repo policy/config problem. |
| `playground-e2e-diagnoser` | Collect failing page identity, console errors, screenshots, and runtime state. |
| Safe-output verification policy | Confirm branch pushes and comments landed before reporting success. |
| Attempt memory policy | Store semantic attempts, failure signatures, and push outcomes. |
| Final gate reporting policy | Separate "mergeable by Git" from `evergreen-ready` and "merge-ready". |

Conditional repair references this PR hints at:

| Skill | Trigger |
| --- | --- |
| `autoloop-coordinator` | Branch starts with `autoloop/` or PR has `autoloop` label. |
| `api-contract-gate-repair` | Public API/dataframe/statistics behavior changes. |
| `docs-release-gate-repair` | Playground examples or generated docs changed. |
| `performance-gate-repair` | Large core array changes or numerical kernels. |

### 7. Deterministic lint repair is not being exhausted first

The latest `Test & Lint` failure is mostly Biome output: formatting changes, import ordering, unused suppression comments, explicit return-type requirements, and forbidden `node:*` imports in a test file. Many of these are mechanical. Some are policy questions. Either way, this should not require an expensive open-ended reasoning loop as the first move.

Design implication: deterministic repair should be a first-class skill with a command allowlist and a small patch budget.

Recommended change:

- Read `package.json`, `biome.json`, and CI workflow commands.
- Run the exact repo-native formatter/linter command in fix mode where safe.
- Separate safe fixes from unsafe fixes.
- For rule-policy conflicts, route to `lint-policy-review` before editing.
- Record which deterministic command fixed which signature.

### 8. E2E failures are being underdiagnosed

Evergreen previously described Playwright timeouts as flakes. Later it correctly found a page initialization bug in `playground/xml.html`. The current failure is again a timeout waiting for Run buttons to become enabled. The log alone does not identify which page failed, and the workflow needs better evidence before deciding "flake" or "bug."

Design implication: UI/E2E failures need an evidence-producing skill, not a guess.

Recommended change:

- Modify or wrap the E2E harness to print the page file before each run.
- On failure, collect screenshot, HTML snapshot, console errors, page errors, failed network requests, and disabled button state.
- Reproduce only the failing page locally if possible.
- Classify as `app-bug`, `test-bug`, `environment`, or `flake`.
- Only rerun as a flake after a clean evidence threshold.

### 9. Repo memory is too weak and too lossy

Current memory is markdown-only attempt state: head SHA, attempts, last run, last result. That is not enough for PR #323. The workflow needs to know which push attempts failed, which failure signatures repeated, which fixes were attempted, which comments are stale, and whether Autoloop advanced the PR after Evergreen acted.

Design implication: memory should be structured and queryable.

Recommended change:

```json
{
  "pr": 323,
  "semantic_head_key": "tree-or-patch-key",
  "latest_head_sha": "40f6eaa...",
  "failure_signature": {
    "check": "Test & Lint",
    "tool": "biome",
    "class": "format/lint-policy",
    "files": ["src/core/arrays/string_array.ts", "tests/xval/runner.test.ts"]
  },
  "attempts": [
    {
      "time": "2026-06-24T19:30:00Z",
      "skill": "deterministic-repair",
      "action": "biome write",
      "safe_output": "not_attempted|succeeded|failed",
      "result": "fixed|partial|blocked|no-op"
    }
  ],
  "last_comment_id": 123456,
  "next_action": "human-review|rerun-ci|apply-fix|give-up"
}
```

### 10. The safety envelope is too broad for a default workflow

The current safe outputs allow pushes/comments against `*`, with protected files allowed. That makes sense for a trusted experimental repo, but a drop-in workflow should require an explicit trust boundary. For v1, the `evergreen` label is that trust boundary.

Design implication: stage 1 should be active but label-gated.

Recommended change:

- Default safe outputs include comments, labels, PR branch pushes, and workflow
  activation for `evergreen`-labeled PRs. Branch freshness is controller-owned.
- Branch pushes require the `evergreen` label.
- Protected or forbidden files are decided during install.
- Direct merge outputs are absent in v1.

### 11. Cost is not tied to accepted outcomes

PR comments show Evergreen runs with hundreds of AIC, and earlier runs with very high token counts. That cost may be acceptable when it creates a green PR, but it is unacceptable when safe output fails or when the same failure signature repeats.

Design implication: budget belongs in the orchestrator, not just the engine config.

Recommended change:

- Track AIC per accepted outcome.
- Stop after repeated safe-output failures.
- Stop after repeated failure signatures.
- Use small-model skills for intake, log parsing, dedupe, and deterministic command selection.
- Use larger reasoning only when a skill reports a genuine design/code ambiguity.

### 12. Merge gates are underspecified

GitHub can report the branch as mergeable while the PR is still not actually merge-ready. PR #323 has no approvals, an outstanding requested reviewer, failing CI, skipped gates, enormous scope, and very high automation churn.

Design implication: "mergeable" is not enough. `evergreen-ready` and "merge-ready" must be based on configured gates, not just Git's mergeability flag.

Recommended change:

- `evergreen-ready`: deterministic controller confirms configured gates currently pass for the current head.
- `status/merge-ready`: all required checks, approvals, unresolved threads, labels, docs gates, and branch policy pass.
- Never mark readiness after a failed push.

## Proposed Replacement Loop

```mermaid
flowchart TD
    trigger{"Human or schedule trigger"} --> intake["pr-intake"]
    intake --> allowed{"Eligible? labels, draft, ignore, budget"}
    allowed -->|No| noop["Comment/no-op or skip silently"]
    allowed -->|Yes| gates["merge-gate + ci-run-deduper"]
    gates --> pending{"Any checks pending?"}
    pending -->|Yes| wait["Wait; do not rerun or patch"]
    pending -->|No| route["Orchestrator chooses skills"]
    route --> det["deterministic-repair"]
    det --> specialists["Conditional repair references"]
    specialists --> plan{"Safe action justified?"}
    plan -->|No| report["Evidence report"]
    plan -->|Yes| push["Safe output: constrained branch push"]
    push --> verify["Safe-output policy reloads PR head"]
    verify -->|failed| blocked["Blocked: push failed"]
    verify -->|succeeded| ci["Wait for CI on new head"]
    ci --> gates
    report --> memory["Structured memory"]
    blocked --> memory
```

## Concrete Workflow Changes For This Work

### Stage 1: drop-in workflow

- One persistent label, `evergreen`, opts the PR into full Evergreen work.
- Once labeled, Evergreen may push fixes, ask the controller to update the PR
  branch from the base branch, trigger or rerun workflows, edit high-risk files
  unless install-time policy forbids them, and keep monitoring.
- Do not merge PRs directly in v1.
- If GitHub auto-merge is enabled, warn during install that making a PR mergeable may indirectly merge it.
- Use per-PR quotas. On exhaustion, remove `evergreen`, add `evergreen-exhausted`, and leave a terse comment.
- Runtime packages: `evergreen-diagnose` and `evergreen-repair`; verification,
  memory, and reporting remain always-on policy.

### Stage 2: custom for one PR at a time

- Tune the installed ready/mergeability criteria against one labeled PR.
- Enable `playground-e2e-diagnoser` and repo-specific lint commands.
- Add structured PR memory.
- Tune branch update, reviewer-request, draft-ready, protected-file, and review-thread policies.
- For Autoloop PRs, add `autoloop-coordinator`.

### Stage 3: custom for all PRs

- Scheduled runs process `evergreen`-labeled PRs.
- Queue ranking uses human labels, recent human comments, gate proximity, and cost.
- Per-PR concurrency prevents overlapping work.
- Per-PR quotas are enforced by semantic failure signature.
- Velocity report tracks time-to-green, time-to-review, CI reruns, accepted outcomes, and AIC per accepted outcome.

## Labels That Matter For PR #323

| Label | Why it matters |
| --- | --- |
| `evergreen` | Human grants Evergreen permission to work this PR until ready or exhausted. |
| `evergreen-ready` | Deterministic controller confirms configured gates are satisfied for the current head; monitoring continues. |
| `evergreen_active` | Controller-owned lease while an Evergreen run is working this PR. |
| `evergreen-blocked` | Evergreen found a blocker but may still have other work to do. |
| `evergreen-human-needed` | Human input is needed for a policy, credential, review, or protected edit. |
| `evergreen-exhausted` | Per-PR quota is exhausted; remove `evergreen` until a human reapplies it. |
| `priority/p0` | This PR should jump the queue. |
| `gate/ci-failing` | Current automated gate is red. |
| `gate/review-required` | Reviewer action is still required. |
| `gate/needs-author` | Human/Autoloop author input needed. |

## Slash Commands That Matter

Slash commands are optional after v1. They should not bypass the `evergreen` label gate.

| Command | Expected behavior |
| --- | --- |
| `/pr-gates` | Report current gates without edits. |
| `/pr-fix-ci` | Diagnose failing CI and propose/apply only CI fixes. |
| `/pr-green` | Full orchestrator pass. |
| `/pr-ignore` | Apply `agent/ignore`. |

## Test Fixtures To Add

| Fixture | What it proves |
| --- | --- |
| Push safe-output failure | Workflow does not claim the fix landed. |
| Empty CI-trigger commit | Attempt counter does not reset semantic failure budget. |
| Ready label before CI completes | `evergreen-ready` is controller-owned and cannot be added until configured gates pass on the final current head SHA. |
| Stale ready label | `evergreen-ready` is removed deterministically when head SHA, CI state, branch freshness, conflicts, or configured gates stop being ready. |
| Duplicate push/pull_request checks | CI dedupe reports one logical gate. |
| Biome formatting failure | Deterministic repair runs before reasoning. |
| Biome rule-policy conflict | Lint policy skill asks for or creates a config decision. |
| Playwright disabled Run buttons | E2E diagnoser captures page file, screenshot, console, and network evidence. |
| Autoloop adds commit after Evergreen fix | Coordinator notices moving target and re-routes instead of claiming done. |
| Giant PR over threshold | Orchestrator recommends split/human review, not endless patching. |
| Requested reviewer with no approval | Ready-for-review and merge-ready remain separate. |
| Repeated same failure signature | Workflow stops and leaves a clear blocked comment. |

## Bottom Line

PR #323 is not merely a broken PR. It is a workflow observability and control failure. The next Evergreen design should treat this case as a regression fixture:

- no unverified success comments,
- no raw-SHA retry reset,
- no default repo-wide write behavior,
- no "flake" claim without E2E evidence,
- no giant prompt where skills and orchestration should exist,
- no budget spend without accepted-outcome accounting.

If the new workflow handles PR #323 cleanly, it will handle ordinary PRs with much less drama.
