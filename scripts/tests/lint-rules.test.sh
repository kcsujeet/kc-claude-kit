#!/usr/bin/env bash
# Tests scripts/lint-rules.sh and scripts/check-test-coverage.sh in throwaway repos shaped like the
# kit. Each failing case is a drift the kit has had or would have; each clean case is a real
# pattern of the kit's that must not be flagged.
set -euo pipefail

scripts_dir="$(cd "$(dirname "$0")/.." && pwd)"
work_dir=$(mktemp -d)
trap 'rm -rf "$work_dir"' EXIT
passes=0
failures=0

# Runs <checker> in <repo>; expects it to pass or to print a line containing <expected>.
check() {
  local label=$1 checker=$2 repo=$3 expected=$4 output status=0
  output=$(cd "$repo" && git add -A && bash "$scripts_dir/$checker" 2>&1) || status=$?
  if { [ "$expected" = clean ] && [ "$status" -eq 0 ]; } ||
    { [ "$expected" != clean ] && [ "$status" -ne 0 ] && grep -qF "$expected" <<< "$output"; }; then
    echo "ok   $label"
    passes=$((passes + 1))
  else
    echo "FAIL $label (expected: $expected; got status $status: $output)"
    failures=$((failures + 1))
  fi
}

# A repo with one skill, one agent naming a script, and that script with its test.
new_kit() {
  local repo=$1
  mkdir -p "$repo/plugins/kit-a/skills/testing" "$repo/plugins/kit-a/agents" "$repo/plugins/kit-a/scripts" "$repo/plugins/kit-a/tests"
  git -C "$repo" init -q
  printf -- '---\nname: testing\n---\nEvery new behavior has a test.\n' > "$repo/plugins/kit-a/skills/testing/SKILL.md"
  # shellcheck disable=SC2016  # backticks are literal Markdown
  printf -- '---\nname: tester\n---\nRun `list-tests.sh`.\n' > "$repo/plugins/kit-a/agents/tester.md"
  printf '#!/usr/bin/env bash\necho tests\n' > "$repo/plugins/kit-a/scripts/list-tests.sh"
  printf '#!/usr/bin/env bash\nbash ../scripts/list-tests.sh\n' > "$repo/plugins/kit-a/tests/list-tests.test.sh"
}

# --- rules lint -------------------------------------------------------------------------
new_kit "$work_dir/clean"
check "lint: a script that exists is clean" lint-rules.sh "$work_dir/clean" clean

# The pipe is passed in as an argument, so this file's own lines don't read as the pattern.
pipe='|'
new_kit "$work_dir/pipe-grep"
# shellcheck disable=SC2016  # shell text for the fixture, not expanded here
printf '#!/usr/bin/env bash\nset -euo pipefail\nprintf "%%s" "$list" %s grep -Fq "$name" && echo found\n' "$pipe" > "$work_dir/pipe-grep/plugins/kit-a/scripts/list-tests.sh"
check "lint: printf piped into grep -q under pipefail fails" lint-rules.sh "$work_dir/pipe-grep" "list-tests.sh:3: pipes printf or echo into grep -q under pipefail"
new_kit "$work_dir/here-string"
# shellcheck disable=SC2016  # shell text for the fixture, not expanded here
printf '#!/usr/bin/env bash\nset -euo pipefail\ngrep -Fq "$name" <<< "$list" && echo found\n# printf "%%s" "$list" %s grep -q in a comment\n' "$pipe" > "$work_dir/here-string/plugins/kit-a/scripts/list-tests.sh"
# shellcheck disable=SC2016  # shell text for the fixture, not expanded here
printf '#!/usr/bin/env bash\nprintf "%%s" "$list" %s grep -q x\n' "$pipe" > "$work_dir/here-string/plugins/kit-a/scripts/no-pipefail.sh"
check "lint: a here-string, a comment and a script without pipefail are clean" lint-rules.sh "$work_dir/here-string" clean

new_kit "$work_dir/changelog"
# shellcheck disable=SC2016  # backticks are literal Markdown
printf -- '- Removed `review-mode.sh`.\n' > "$work_dir/changelog/plugins/kit-a/CHANGELOG.md"
check "lint: a plugin CHANGELOG naming a removed script is history, not drift" lint-rules.sh "$work_dir/changelog" clean

new_kit "$work_dir/renamed-script"
# shellcheck disable=SC2016  # backticks are literal Markdown
# shellcheck disable=SC2016  # backticks are literal Markdown
printf 'Enumerate with the `loose-assertions.sh` scan.\n' >> "$work_dir/renamed-script/plugins/kit-a/skills/testing/SKILL.md"
check "lint: a skill naming a script that was renamed or removed is flagged" lint-rules.sh "$work_dir/renamed-script" "names loose-assertions.sh, which is not in the repo"

new_kit "$work_dir/links-ok"
mkdir -p "$work_dir/links-ok/docs"
printf '# Architecture\n' > "$work_dir/links-ok/docs/architecture.md"
# shellcheck disable=SC2016  # backticks are literal Markdown
printf 'Attach with ![alt](<file>). See [layout](docs/architecture.md#layout), [site](https://example.com/x.md), [here](#top) and [skill](plugins/kit-a/skills/testing/SKILL.md). Also `docs/architecture.md`.\n' > "$work_dir/links-ok/README.md"
printf 'See [back](../README.md) and [sibling](architecture.md).\n' >> "$work_dir/links-ok/docs/architecture.md"
check "lint: resolving links, anchors, http links and docs paths are clean" lint-rules.sh "$work_dir/links-ok" clean

new_kit "$work_dir/stale-link"
printf 'More in [the reference](docs/reference.md#install).\n' > "$work_dir/stale-link/README.md"
check "lint: a README link to a file that does not exist is flagged" lint-rules.sh "$work_dir/stale-link" "README.md: links to docs/reference.md, which is not in the repo"

new_kit "$work_dir/stale-relative-link"
printf 'See [other](../missing.md).\n' >> "$work_dir/stale-relative-link/plugins/kit-a/agents/tester.md"
check "lint: a relative link in a plugin file is resolved from that file" lint-rules.sh "$work_dir/stale-relative-link" "links to ../missing.md"

new_kit "$work_dir/stale-docs-path"
# shellcheck disable=SC2016  # backticks are literal Markdown
printf 'Details in `docs/reference.md`.\n' > "$work_dir/stale-docs-path/CLAUDE.md"
check "lint: a backticked docs path that does not exist is flagged" lint-rules.sh "$work_dir/stale-docs-path" "CLAUDE.md: links to docs/reference.md"

new_kit "$work_dir/plugin-docs-path"
# shellcheck disable=SC2016  # backticks are literal Markdown
printf 'Use the repo template in `docs/pull_request_template.md`.\n' >> "$work_dir/plugin-docs-path/plugins/kit-a/agents/tester.md"
check "lint: a docs path in plugin text names the installing repo's file and is not flagged" lint-rules.sh "$work_dir/plugin-docs-path" clean

new_kit "$work_dir/renamed-skill"
printf -- '---\nname: find-cause\n---\n' > "$work_dir/renamed-skill/plugins/kit-a/skills/testing/SKILL.md"
check "lint: a skill named other than its folder is flagged" lint-rules.sh "$work_dir/renamed-skill" "plugins/kit-a/skills/testing/SKILL.md: is named 'find-cause', not 'testing' as its folder"

new_kit "$work_dir/renamed-agent"
printf -- '---\nname: grader\n---\n' > "$work_dir/renamed-agent/plugins/kit-a/agents/tester.md"
check "lint: an agent named other than its file is flagged" lint-rules.sh "$work_dir/renamed-agent" "plugins/kit-a/agents/tester.md: is named 'grader', not 'tester' as its file"

# --- test coverage ----------------------------------------------------------------------
new_kit "$work_dir/covered"
check "coverage: a script its plugin's test names passes" check-test-coverage.sh "$work_dir/covered" clean

new_kit "$work_dir/untested"
printf '#!/usr/bin/env bash\necho size\n' > "$work_dir/untested/plugins/kit-a/scripts/pass-size.sh"
check "coverage: a new script with no test is flagged" check-test-coverage.sh "$work_dir/untested" "plugins/kit-a/scripts/pass-size.sh has no test"

echo "$passes passed, $failures failed"
[ "$failures" -eq 0 ]
