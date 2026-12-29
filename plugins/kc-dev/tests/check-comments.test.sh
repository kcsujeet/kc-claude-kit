#!/usr/bin/env bash
# Tests skills/comment-on-pr/scripts/check-comments.sh: a finding that is in no comment is named.
# shellcheck disable=SC2016 # the backticks around a path are part of the text
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
check=$(dirname "$tests_dir")/skills/comment-on-pr/scripts/check-comments.sh
work_dir=$(mktemp -d)
trap 'rm -rf "$work_dir"' EXIT
# shellcheck source=lib/assertions.sh
. "$tests_dir/lib/assertions.sh"

run_check() { local output status=0; output=$(bash "$check" "$@" 2>&1) || status=$?; if [ "$status" -eq 0 ]; then echo clean; else printf '%s\n' "$output"; fi; }
comments=$work_dir/comments.json
report=$work_dir/report.md
echo '{"event": "COMMENT", "comments": [{"path": "src/orders/form.ts", "line": 8, "body": "Please trim it once."}]}' > "$comments"

echo '- 🟡 `src/orders/form.ts:8` Trimmed twice.' > "$report"
expect_eq "a finding with its comment passes" clean "$(run_check "$report" "$comments")"

echo '- 🟡 `src/orders/form.ts:9` The filter is added by a spread.' >> "$report"
expect_eq "one lost while rewording is named" \
  'src/orders/form.ts:9 has no comment; write one on that line, or put it under "Left out" with the reason' "$(run_check "$report" "$comments")"

printf '**Left out:** `src/orders/form.ts:9` the comment on line 8 asks for it\n' >> "$report"
expect_eq "one left out with a reason passes" clean "$(run_check "$report" "$comments")"
sed -i.bak 's/ the comment on line 8 asks for it//' "$report"
expect_contains "one left out without a reason does not" "form.ts:9 has no comment" "$(run_check "$report" "$comments")"

printf -- '- 🟡 `src/orders/form.ts:8` Trimmed twice.\n**Dropped:** `src/orders/list.ts:3` does not hold\n' > "$report"
expect_eq "a dropped finding needs no comment" clean "$(run_check "$report" "$comments")"

status=0; bash "$check" "$report" > /dev/null 2>&1 || status=$?
expect_eq "no comments file is a usage error" 2 "$status"
echo '{}' > "$comments"
status=0; bash "$check" "$report" "$comments" > /dev/null 2>&1 || status=$?
expect_eq "a file without comments is a usage error" 2 "$status"

exit "$failures"
