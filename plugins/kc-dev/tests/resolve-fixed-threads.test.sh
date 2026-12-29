#!/usr/bin/env bash
# Tests skills/comment-on-pr/scripts/resolve-fixed-threads.sh: a thread answered with a commit is resolved, any other is left.
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
resolve=$(dirname "$tests_dir")/skills/comment-on-pr/scripts/resolve-fixed-threads.sh
work_dir=$(mktemp -d)
trap 'rm -rf "$work_dir"' EXIT
# shellcheck source=lib/assertions.sh
. "$tests_dir/lib/assertions.sh"

# A stand-in for gh: answers the query from a file and writes down each thread it is asked to resolve.
mkdir "$work_dir/bin"
cat > "$work_dir/bin/gh" <<'GH'
#!/usr/bin/env bash
case "$*" in
  *resolveReviewThread*) [ ! -e "$GH_DIR/refuse" ] || exit 1; last=${!#}; echo "${last#id=}" >> "$GH_DIR/resolved" ;;
  *) cat "$GH_DIR/threads.json" ;;
esac
GH
chmod +x "$work_dir/bin/gh"
export PATH="$work_dir/bin:$PATH" GH_DIR=$work_dir
link=https://github.com/a/shop/pull/7
sha=0123456789abcdef0123456789abcdef01234567

# page <author> <thread>...: one page of threads, each "<id>|<resolved>|<who spoke last>|<what they said>".
page() {
  local author=$1
  shift
  printf '%s\n' "$@" | jq -Rcn --arg author "$author" '[inputs | split("|") | {id: .[0], isResolved: (.[1] == "yes"), path: "src/\(.[0]).ts",
    line: 3, comments: {nodes: [{author: {login: .[2]}, body: .[3]}]}}] as $threads
    | {data: {viewer: {login: "me"}, repository: {pullRequest: {author: {login: $author}, reviewThreads: {nodes: $threads}}}}}'
}
run_resolve() { status=0; output=$(bash "$resolve" "$@" 2>&1) || status=$?; }

{ page me "fixed|no|me|Trimmed once now. $sha" "declined|no|me|I left it, since the list is short." "closed|yes|me|Done. $sha"
  page me "second-page|no|me|Done in $sha." "quoted|no|reviewer|Is $sha enough?"; } > "$work_dir/threads.json"
run_resolve "$link"
expect_eq "each open thread is named with what happened to it" "resolved: src/fixed.ts:3
left for the reviewer: src/declined.ts:3
resolved: src/second-page.ts:3
needs an answer: src/quoted.ts:3" "$output"
expect_eq "only the fixed ones are resolved" "fixed second-page" "$(paste -sd ' ' - < "$work_dir/resolved")"
expect_eq "a thread without an answer fails" 1 "$status"

page me "declined|no|me|I left it." > "$work_dir/threads.json"
run_resolve "$link"
expect_eq "one left for the reviewer does not" 0 "$status"

touch "$work_dir/refuse"
page me "fixed|no|me|Done. $sha" > "$work_dir/threads.json"
run_resolve "$link"
expect_eq "a refusal is said, not hidden" "1 could not be resolved: src/fixed.ts:3" "$status $(tail -1 <<< "$output")"
rm "$work_dir/refuse" "$work_dir/resolved"

page someone "fixed|no|me|Done. $sha" > "$work_dir/threads.json"
run_resolve "$link"
expect_eq "someone else's pull request is refused" 2 "$status"
expect_eq "and nothing in it is resolved" no "$([ -e "$work_dir/resolved" ] && echo yes || echo no)"
run_resolve 7
expect_eq "a bare number is a usage error" 2 "$status"

exit "$failures"
