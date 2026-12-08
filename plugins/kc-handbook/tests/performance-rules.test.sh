#!/usr/bin/env bash
# Checks that the performance topic keeps its boundary-payload box and sweep, that the security topic
# grades the same sweep's request-input hits, and that the correctness topic preloads the topic so
# the box is graded. The sweep's exact output is pinned by tests/sweeps/performance.sh.
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
plugin_dir=$(dirname "$tests_dir")
repo_dir=$(cd "$plugin_dir/../.." && pwd)
skill="$plugin_dir/skills/performance/SKILL.md"
security_skill="$plugin_dir/skills/security/SKILL.md"
sweep="$plugin_dir/skills/performance/scripts/boundary-payloads.sh"

failures=0
fail_rule_check() { echo "FAIL $1"; failures=$((failures + 1)); }
# shellcheck source=lib/box-text.sh
. "$tests_dir/lib/box-text.sh"
require_box_text() { box_has "$(basename "$(dirname "$1")")" "$2" "$3" || fail_rule_check "$2 box must carry: $3"; }

require_box_text "$skill" §PF1 'sized for the receiver'
require_box_text "$skill" §PF1 'boundary-payloads.sh'
require_box_text "$skill" §PF1 'grepped boundary payloads: 0 hits'
grep -qE '^### §PF1\. ' "${skill%SKILL.md}references/detail.md" || fail_rule_check "§PF1 has a checklist box but no detail section"
sed -n '/^## Sweeps/,$p' "$skill" | grep -q 'skills/performance/scripts/boundary-payloads.sh' || fail_rule_check "§PF1: Sweeps must list boundary-payloads.sh"
require_box_text "$security_skill" §SEC10 'Raw request input never reaches a job, log, cache or event'
require_box_text "$security_skill" §SEC10 'boundary-payloads.sh'
sed -n '/^## Sweeps/,$p' "$security_skill" | grep -q 'skills/performance/scripts/boundary-payloads.sh' || fail_rule_check "§SEC10: security Sweeps must list boundary-payloads.sh"
# shellcheck disable=SC2016 # the pattern holds literal backticks from the Markdown it checks
if ! grep -qE '^\| security, performance \|' "$repo_dir/plugins/kc-reviewer/agents/reviewer.md" || ! grep -q 'run_topic performance' "$repo_dir/plugins/kc-reviewer/scripts/select-topics.sh"; then
  fail_rule_check "§PF1: performance must be its own topic (select-topics.sh runs it, the reviewer grades it), or no topic grades the box"
fi
[ -x "$sweep" ] || fail_rule_check "boundary-payloads.sh must be executable"

[ "$failures" -eq 0 ] && echo "ok   performance rules"
exit "$failures"
