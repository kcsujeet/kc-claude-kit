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
  printf 'Every new behavior has a test.\n' > "$repo/plugins/kit-a/skills/testing/SKILL.md"
  # shellcheck disable=SC2016  # backticks are literal Markdown
  printf 'Run `list-tests.sh`.\n' > "$repo/plugins/kit-a/agents/tester.md"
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

# --- test coverage ----------------------------------------------------------------------
new_kit "$work_dir/covered"
mkdir -p "$work_dir/covered/plugins/kit-b/scripts" "$work_dir/covered/plugins/kit-a/scripts/lib" \
  "$work_dir/covered/plugins/kit-a/skills/testing/scripts" "$work_dir/covered/plugins/kit-a/tests/scans/testing/class-assertions" \
  "$work_dir/covered/scripts"
ln -s ../../kit-a/scripts/list-tests.sh "$work_dir/covered/plugins/kit-b/scripts/list-tests.sh"
printf '#!/usr/bin/env bash\n' > "$work_dir/covered/plugins/kit-a/skills/testing/scripts/class-assertions.sh"
printf '+expect(el.className)\n' > "$work_dir/covered/plugins/kit-a/tests/scans/testing/class-assertions/input.diff"
printf '# shellcheck shell=bash\n' > "$work_dir/covered/plugins/kit-a/scripts/lib/diff-lines.sh"
printf 'plugins/kit-a/scripts/lib/diff-lines.sh sourced by every scan, run through their fixtures\n' > "$work_dir/covered/scripts/test-coverage-exempt.txt"
check "coverage: a tested script, its symlinked copy, a scan fixture and an exempt library pass" check-test-coverage.sh "$work_dir/covered" clean

new_kit "$work_dir/untested"
printf '#!/usr/bin/env bash\necho size\n' > "$work_dir/untested/plugins/kit-a/scripts/pass-size.sh"
check "coverage: a new script with no test is flagged" check-test-coverage.sh "$work_dir/untested" "plugins/kit-a/scripts/pass-size.sh has no test"

new_kit "$work_dir/bare-exempt"
mkdir -p "$work_dir/bare-exempt/scripts"
printf '#!/usr/bin/env bash\n' > "$work_dir/bare-exempt/plugins/kit-a/scripts/pass-size.sh"
printf 'plugins/kit-a/scripts/pass-size.sh\n' > "$work_dir/bare-exempt/scripts/test-coverage-exempt.txt"
check "coverage: an exemption with no reason doesn't count" check-test-coverage.sh "$work_dir/bare-exempt" "plugins/kit-a/scripts/pass-size.sh has no test"

new_kit "$work_dir/dangling"
mkdir -p "$work_dir/dangling/plugins/kit-b/scripts"
ln -s ../../kit-a/scripts/gather-review.sh "$work_dir/dangling/plugins/kit-b/scripts/gather-review.sh"
check "coverage: a shared copy linked to a script that was renamed away is flagged" check-test-coverage.sh "$work_dir/dangling" "plugins/kit-b/scripts/gather-review.sh has no test"

echo "$passes passed, $failures failed"
[ "$failures" -eq 0 ]
