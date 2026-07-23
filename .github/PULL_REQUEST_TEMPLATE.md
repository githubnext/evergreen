## Summary

Describe the behavior or documentation change and why it is needed.

## Validation

- [ ] `gh aw compile --dir workflows --validate --strict --approve --no-check-update`
- [ ] `gh aw validate --dir workflows --strict --no-check-update`
- [ ] `ruby tests/readiness_state_machine_test.rb`
- [ ] `git diff --check`
- [ ] Generated lockfiles are committed and were not edited directly
- [ ] Install, policy, and design docs remain consistent with workflow behavior

## Security

- [ ] No secrets, private logs, or repository-specific credentials are included
- [ ] New permissions, action references, network domains, and write paths are justified
