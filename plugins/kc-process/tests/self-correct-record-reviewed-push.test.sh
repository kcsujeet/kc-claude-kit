#!/usr/bin/env bash
# Tests self-correct-record.sh reviewed-push (§SC9): a later push starts from the newest content that was both reviewed and
# pushed, and from nothing when there is none, so unreviewed work is never left out.
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=../../kc-reviewer/tests/lib/harness.sh
. "$tests_dir/../../kc-reviewer/tests/lib/harness.sh"
record_script="$(dirname "$tests_dir")/scripts/self-correct-record.sh"
gather="$tests_dir/../../kc-reviewer/scripts/gather-review.sh"
export KC_SELF_CORRECT_DIR="$work_dir/records"
mkdir -p "$KC_SELF_CORRECT_DIR"
repo="$work_dir/repo"
git init -q -b main "$repo"
echo 'total=1' > "$repo/cart.sh"
run_git_in "$repo" add -A && run_git_in "$repo" commit -q -m base
run_git_in "$repo" checkout -q -b sale-badge
echo 'total=2' > "$repo/cart.sh"
run_git_in "$repo" commit -qam badge
get_reviewed_push() { (cd "$repo" && bash "$record_script" reviewed-push main); }
# push_to <remote>: marks the branch's commit as pushed there.
push_to() { git -C "$repo" update-ref "refs/remotes/$1/sale-badge" HEAD; }
write_record() { printf 'tree=%s\nclean=%s\n' "$reviewed_tree" "$1" > "$KC_SELF_CORRECT_DIR/$reviewed_tree"; }
reviewed_tree=$(git -C "$repo" rev-parse 'HEAD^{tree}')

write_record yes
expect_eq "§SC9 a first push is reviewed whole" "" "$(get_reviewed_push)"
push_to origin
write_record no
expect_eq "§SC9 so is a pushed change whose record is not clean" "" "$(get_reviewed_push)"
write_record yes
expect_eq "§SC9 a later push starts from the reviewed content that was pushed" "$reviewed_tree" "$(get_reviewed_push)"
echo 'refund' > "$repo/refund.sh"
run_git_in "$repo" add -A && run_git_in "$repo" commit -q -m "pushed with no review"
push_to origin
expect_eq "§SC9 a push that skipped review does not move the start" "$reviewed_tree" "$(get_reviewed_push)"
(cd "$repo" && bash "$gather" --worktree main --since-tree "$(get_reviewed_push)" --out-dir "$work_dir/out" > /dev/null)
expect_eq "§SC9 so the next review still reads it" "refund.sh" "$(cat "$work_dir/out/changed-files.txt")"

git -C "$repo" update-ref -d refs/remotes/origin/sale-badge
git -C "$repo" remote add fork "$work_dir/fork.git"
git -C "$repo" config branch.sale-badge.pushRemote fork
push_to fork
expect_eq "§SC9 the remote the branch pushes to is the one that counts" "$reviewed_tree" "$(get_reviewed_push)"
run_git_in "$repo" checkout -q --detach
expect_eq "with no branch there is nothing pushed" "" "$(get_reviewed_push)"
unknown_status=0; (cd "$repo" && bash "$record_script" reviewed-push no-such-base) > /dev/null 2>&1 || unknown_status=$?
expect_eq "an unknown base is a usage error" 2 "$unknown_status"

finish
