#!/usr/bin/env bash
# Checks kc-process:delegate's delegation tree: every role runs on the strongest model and none names a
# weaker one (the kit uses no mid tier), sessions and reviewer agents keep their effort, and the
# graph of the tree in docs/architecture.md agrees.
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
plugin_dir=$(dirname "$tests_dir")
repo_root=$(dirname "$(dirname "$plugin_dir")")
skill="$plugin_dir/skills/delegate/SKILL.md"
architecture="$repo_root/docs/architecture.md"

failures=0
fail() { echo "FAIL $1"; failures=$((failures + 1)); }

# Prints the model column of the tree row whose first column starts with <role>.
model_of() { awk -F'|' -v role="$1" 'index($2, " " role) == 1 { print $3; exit }' "$skill"; }

# expect_strongest <role>: the row exists, names the strongest model, and names no weaker one.
expect_strongest() {
  local role=$1 model
  model=$(model_of "$role")
  if [ -z "$model" ]; then fail "kc-process:delegate tree: no row for \"$role\""; return; fi
  case "$model" in *strongest*) ;; *) fail "kc-process:delegate tree: \"$role\" is not on the strongest model ($model)" ;; esac
  if grep -Eiq 'mid|sonnet|haiku|weaker' <<< "$model"; then fail "kc-process:delegate tree: \"$role\" names a weaker model ($model)"; fi
}

for role in "Orchestrating (main) session" "Child session that decides" "Mechanical session" "Hands-on agent" "Reviewer agent" "Unnamed agent"; do
  expect_strongest "$role"
done
# Sessions keep their effort: high for the orchestrator, medium for child and mechanical sessions.
effort_of() { awk -F'|' -v role="$1" 'index($2, " " role) == 1 { gsub(/ /, "", $4); print $4; exit }' "$skill"; }
for role_effort in "Orchestrating (main) session=high" "Child session that decides=medium" "Mechanical session=medium" "Reviewer agent=medium"; do
  role=${role_effort%=*}
  effort=$(effort_of "$role")
  [ "$effort" = "${role_effort#*=}" ] || fail "kc-process:delegate tree: \"$role\" effort is \"$effort\", not ${role_effort#*=}"
done

grep -q 'Whatever decides .* runs on the strongest model' "$skill" || fail "kc-process:delegate: the decide-on-strongest rule is missing"

# The architecture graph: every node on the strongest model, styled alike, and no weaker model named in it.
for node in M T U X H G; do
  grep -qE "^ *class [A-Z,]*${node}[A-Z,]* decide$" "$architecture" || fail "architecture graph: node $node is not styled as the strongest model"
done
if awk '/^```mermaid/,/^```$/' "$architecture" | grep -Eiq 'sonnet|haiku|execute'; then fail "architecture graph: names a weaker model or an executing style"; fi
grep -q 'skills/delegate/SKILL.md' "$architecture" || fail "architecture graph: no link to kc-process:delegate"

[ "$failures" -eq 0 ] && echo "ok   delegation tree"
exit "$failures"
