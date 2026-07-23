# frozen_string_literal: true

require "open3"
require "pathname"
require "yaml"

root = Pathname(__dir__).join("..").expand_path
workflow = YAML.load_file(root.join("workflows/evergreen.lock.yml"))
evaluate_step = workflow.fetch("jobs").fetch("preflight").fetch("steps").find do |step|
  step["id"] == "evaluate"
end
abort "preflight evaluate step not found" unless evaluate_step

prefix, separator, = evaluate_step.fetch("run").partition("\nreconcile_ready_label() {")
abort "readiness function boundary not found" if separator.empty?

harness = <<~'BASH'
  OPT_IN_LABEL="evergreen"
  EXHAUSTED_LABEL="evergreen-exhausted"
  default_labels='[{"name":"evergreen"}]'

  make_payload() {
    jq -cn \
      --arg merge "$1" \
      --argjson checks "$2" \
      --argjson labels "$3" \
      '{
        state: "OPEN",
        labels: $labels,
        statusCheckRollup: $checks,
        mergeStateStatus: $merge,
        isDraft: false
      }'
  }

  check_case() {
    local name="$1"
    local expected="$2"
    CHECK_GATE_MODE="$3"
    REQUIRED_CHECKS_JSON="$4"
    local labels="$default_labels"
    local payload
    local actual

    if [ "$#" -ge 7 ]; then
      labels="$7"
    fi

    payload="$(make_payload "$5" "$6" "$labels")"
    actual="$(evaluate_readiness "$payload")"
    if [ "$actual" != "$expected" ]; then
      echo "FAIL: $name expected $expected, got $actual" >&2
      return 1
    fi
    echo "PASS: $name -> $actual"
  }

  check_case "named gate ignores unrelated pending" "ready" "configured" '["ci"]' "CLEAN" '[{"name":"ci","conclusion":"SUCCESS"},{"name":"optional","status":"IN_PROGRESS"}]'
  check_case "named gate pending" "waiting" "configured" '["ci"]' "CLEAN" '[{"name":"ci","status":"IN_PROGRESS"}]'
  check_case "named gate stale" "needs_ci" "configured" '["ci"]' "CLEAN" '[{"name":"ci","conclusion":"STALE"}]'
  check_case "named gate action required" "blocked" "configured" '["ci"]' "CLEAN" '[{"name":"ci","conclusion":"ACTION_REQUIRED"}]'
  check_case "named gate failure" "needs_repair" "configured" '["ci"]' "CLEAN" '[{"name":"ci","conclusion":"FAILURE"}]'
  check_case "named gate missing" "needs_ci" "configured" '["ci"]' "CLEAN" '[]'
  check_case "named gate unknown" "blocked" "configured" '["ci"]' "CLEAN" '[{"name":"ci","conclusion":"STARTUP_FAILURE"}]'
  check_case "all observed ready" "ready" "all-observed" '[]' "CLEAN" '[{"name":"ci","conclusion":"SUCCESS"}]'
  check_case "all observed pending" "waiting" "all-observed" '[]' "CLEAN" '[{"name":"ci","status":"QUEUED"}]'
  check_case "all observed failure" "needs_repair" "all-observed" '[]' "CLEAN" '[{"name":"ci","conclusion":"FAILURE"}]'
  check_case "all observed stale" "needs_ci" "all-observed" '[]' "CLEAN" '[{"name":"ci","conclusion":"STALE"}]'
  check_case "all observed action required" "blocked" "all-observed" '[]' "CLEAN" '[{"name":"ci","conclusion":"ACTION_REQUIRED"}]'
  check_case "all observed empty" "blocked" "all-observed" '[]' "CLEAN" '[]'
  check_case "empty configured fails closed" "blocked" "configured" '[]' "CLEAN" '[]'
  check_case "mode and named gates must agree" "blocked" "all-observed" '["ci"]' "CLEAN" '[{"name":"ci","conclusion":"SUCCESS"}]'
  check_case "behind branch" "needs_branch_update" "configured" '["ci"]' "BEHIND" '[{"name":"ci","conclusion":"SUCCESS"}]'
  check_case "conflicted branch" "blocked" "configured" '["ci"]' "DIRTY" '[{"name":"ci","conclusion":"SUCCESS"}]'
  check_case "unknown mergeability" "waiting" "configured" '["ci"]' "UNKNOWN" '[{"name":"ci","conclusion":"SUCCESS"}]'
  check_case "unlabeled PR" "out_of_scope" "configured" '["ci"]' "CLEAN" '[{"name":"ci","conclusion":"SUCCESS"}]' '[]'
BASH

stdout, stderr, status = Open3.capture3("bash", stdin_data: "#{prefix}\n#{harness}")
$stdout.write(stdout)
$stderr.write(stderr)
exit(status.exitstatus || 1)
