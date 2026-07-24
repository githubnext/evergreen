# Contributing to Evergreen

Evergreen is a source template for GitHub Agentic Workflows. Changes should keep
the install contract, workflow source, generated lockfile, and shared policy
documents in sync.

## Before Opening a Pull Request

1. Edit `workflows/evergreen.md`, not `workflows/evergreen.lock.yml` directly.
2. Update the install guide and design docs when behavior or policy changes.
3. Add or update readiness fixtures when controller state handling changes.
4. Compile and validate with the pinned release toolchain:

   ```bash
   gh extension install github/gh-aw --pin v0.83.2
   gh aw compile --dir workflows --validate --strict --approve --no-check-update
   gh aw validate --dir workflows --strict --no-check-update
   ruby tests/readiness_state_machine_test.rb
   ruby tests/runtime_skills_test.rb
   git diff --check
   ```

5. Commit the regenerated `workflows/evergreen.lock.yml` and any action-lock
   updates with the source change.

When updating Evergreen's runtime skills, commit the skill contents before
installing or qualifying the workflow. gh-aw rewrites local skill paths such as
`.github/skills/evergreen-diagnose` to `owner/repo/path@HEAD` during
`gh aw add`; uncommitted skill changes are not part of that pin. The published
`workflows/evergreen.md` must retain the resulting full-SHA references because
it is a reusable template for other repositories.

Keep changes focused. Do not include repository credentials, CI logs containing
secrets, or private installation policy in issues or pull requests.
