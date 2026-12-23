#!/usr/bin/env bash
# Tests hooks/guard-commands.sh: each of the three blocks holds, the person's yes lets it through, and a command that
# only mentions one is left alone.
set -euo pipefail

hook=${KC_HOOK:-$(cd "$(dirname "$0")/.." && pwd)/hooks/guard-commands.sh}
work_dir=$(cd "$(mktemp -d)" && pwd -P)
trap 'rm -rf "$work_dir"' EXIT
failures=0

# A stand-in for gh: pull request 7 is mine, every other is someone else's; the repo's visibility is a file.
mkdir -p "$work_dir/bin"
cat > "$work_dir/bin/gh" <<'GH'
#!/usr/bin/env bash
echo "$*" >> "$GH_LOG"
case "$*" in
  "api user"*) echo me ;;
  "pr view 7 "*) echo me ;;
  "pr view 404 "*) exit 1 ;;
  "pr view my-branch "*) echo me ;;
  "pr view "*) echo someone ;;
  "api repos/a/b/issues/7 "*) echo me ;;
  "api repos/a/b/issues/8 "*) echo "plain issue" ;;
  "api repos/a/b/issues/"*) echo someone ;;
  "repo view "*secret*) echo PRIVATE ;;
  "repo view "*) cat "$GH_VISIBILITY" 2> /dev/null || exit 1 ;;
esac
GH
chmod +x "$work_dir/bin/gh"
export PATH="$work_dir/bin:$PATH" GH_LOG=$work_dir/gh.log GH_VISIBILITY=$work_dir/visibility
export KC_CLIENT_TERMS=$work_dir/terms.txt
echo PUBLIC > "$GH_VISIBILITY"

git init -q -b main "$work_dir/origin"
git -C "$work_dir/origin" -c user.name=t -c user.email=t@example.test commit -q --allow-empty -m base
git clone -q "$work_dir/origin" "$work_dir/shop" 2> /dev/null
repo=$work_dir/shop
git -C "$repo" remote set-url --push origin https://github.com/a/shop.git
git -C "$repo" config user.name t
git -C "$repo" config user.email t@example.test

run_hook() {
  jq -n --arg command "$1" --arg folder "${2:-$repo}" '{tool_input: {command: $command}, cwd: $folder}' |
    bash "$hook" | jq -r '.hookSpecificOutput | select(.permissionDecision == "deny") | .permissionDecisionReason'
}
expect_blocked() {
  local reason
  reason=$(run_hook "$3" "${4:-$repo}")
  case "$reason" in *"$2"*) echo "ok   blocked: $1" ;; *) echo "FAIL not blocked: $1 (got '$reason')"; failures=$((failures + 1)) ;; esac
}
expect_allowed() {
  local reason
  reason=$(run_hook "$2" "${3:-$repo}")
  if [ -z "$reason" ]; then echo "ok   allowed: $1"; else echo "FAIL blocked: $1 ($reason)"; failures=$((failures + 1)); fi
}

merge="merging a pull request needs"
expect_blocked "a merge" "$merge" 'gh pr merge 5 --squash'
expect_blocked "a merge after another command" "$merge" 'git fetch && gh pr merge 5'
expect_blocked "a merge on its own line" "$merge" $'echo hi\ngh pr merge 5'
# shellcheck disable=SC2016 # the command is text here
expect_blocked "a merge inside a substitution" "$merge" 'out="$(gh pr merge 5)"'
expect_blocked "a merge inside a condition" "$merge" 'if gh pr merge 5; then echo ok; fi'
expect_blocked "a merge through the API" "$merge" 'gh api -X PUT repos/a/b/pulls/5/merge'
expect_blocked "a merge through a quoted API path" "$merge" 'gh api "repos/a/b/pulls/5/merge" --method PUT'
expect_blocked "a merge of my own pull request" "$merge" 'gh pr merge 7'
expect_blocked "a merge through a single-quoted API path" "$merge" "gh api 'repos/a/b/pulls/5/merge' -X PUT"
expect_blocked "a merge between two apostrophes" "$merge" 'git commit -m "don'"'"'t retry" && gh pr merge 5 --subject "it'"'"'s done"'
expect_blocked "a merge after a comment with an apostrophe" "$merge" $'# don\'t wait\ngh pr merge 5 # it\'s fine'
expect_blocked "a merge after a here-string" "$merge" $'cat <<< foo\ngh pr merge 5\nfoo'
expect_blocked "a merge after a heredoc read from stdin" "$merge" $'gh pr edit 7 --body-file - <<\'END-X\'\nit\'s\nEND-X\ngh pr merge 5'
expect_blocked "a merge with the repo flag before the verb" "$merge" 'gh pr -R a/b merge 5'
expect_blocked "a merge through GraphQL" "$merge" "gh api graphql -f query='mutation { mergePullRequest(input: {}) { clientMutationId } }'"
expect_blocked "a merge handed to another shell" "$merge" 'bash -lc "cd /tmp && gh pr merge 5"'
for prefix in 'until' 'while !' 'if !' '!' 'if true; then time' 'command' 'env A=b' 'timeout 60' 'sudo -E'; do
  expect_blocked "a merge after: $prefix" "$merge" "$prefix gh pr merge 5"
done
# shellcheck disable=SC2016 # the command is text here
expect_blocked "a merge in backticks" "$merge" 'out=`gh pr merge 5`'
expect_blocked "a merge in a process substitution" "$merge" 'cat <(gh pr merge 5)'
expect_blocked "a merge in an eval" "$merge" 'eval "gh pr merge 5"'
expect_blocked "a merge cut over two lines" "$merge" $'gh pr \\\n  merge 5'
expect_blocked "a merge after a lone dollar sign" "$merge" 'echo "costs 5$" && gh pr merge 5'
expect_blocked "a merge through an API path with a slash in front" "$merge" 'gh api /repos/a/b/pulls/5/merge -X PUT'
echo 'mutation { mergePullRequest(input: {}) { clientMutationId } }' > "$repo/merge.graphql"
expect_blocked "a merge through a GraphQL file" "$merge" 'gh api graphql -F query=@merge.graphql'
rm "$repo/merge.graphql"
expect_blocked "a merge by the program's full path" "$merge" '/opt/bin/gh pr merge 5'
# shellcheck disable=SC2016 # the command is text here
expect_allowed "a yes beside another variable" 'KC_MERGE_APPROVED=1 GH_TOKEN=$(gh auth token) gh pr merge 5'
expect_allowed "a yes given through env" 'env KC_MERGE_APPROVED=1 gh pr merge 5'
expect_blocked "a yes given to another command" "$merge" 'KC_MERGE_APPROVED=1 git fetch; gh pr merge 5'
# shellcheck disable=SC2016 # the command is text here
expect_allowed "a longer text about merging" $'echo "run $(date)\ngh pr merge 5"'
expect_allowed "the help page" 'gh pr merge --help'
expect_allowed "a merge the person said yes to" 'KC_MERGE_APPROVED=1 gh pr merge 5'
expect_allowed "cancelling a waiting merge" 'gh pr merge 5 --disable-auto'
expect_allowed "asking whether it is merged" 'gh api repos/a/b/pulls/5/merge'
expect_allowed "a text about merging" 'gh pr create --title "gh pr merge now" --body "then gh pr merge 5"'
expect_allowed "a search for the words" "grep -rn 'gh pr merge' docs; git status"
expect_allowed "a file that holds the words" $'cat > notes.md <<\'EOF\'\ngh pr merge 5\nEOF\ngit status'

post="posts on someone else's"
expect_blocked "a comment on someone else's" "$post" 'gh pr comment 5 --body "hello there"'
expect_blocked "a review of someone else's" "$post" 'gh pr review 5 --approve'
expect_blocked "a comment by link" "$post" 'gh pr comment https://github.com/a/b/pull/5 -b hi'
expect_blocked "a line comment through the API" "$post" 'gh api repos/a/b/pulls/5/comments -f body=hi'
expect_blocked "a comment when the author cannot be read" "$post" 'gh pr comment 404 -b hi'
expect_blocked "a comment whose text ends in one of my numbers" "$post" 'gh pr comment 5 -b 7'
expect_blocked "a comment on someone's branch" "$post" 'gh pr comment their-branch -b hi'
# shellcheck disable=SC2016 # the command is text here
expect_blocked "a comment on a number held in a variable" "$post" 'for n in 5 6; do gh pr comment $n -b hi; done'
# shellcheck disable=SC2016 # the command is text here
expect_blocked "a number that changes in a loop" "$post" 'n=7; for n in 5 6; do gh pr comment $n -b hi; done'
# shellcheck disable=SC2016 # the command is text here
expect_blocked "a comment from a folder that cannot be told" "$post" 'cd "$(mktemp -d)" && gh pr comment my-branch -b hi'
expect_blocked "an edit of a comment by its id" "$post" 'gh api -X PATCH repos/a/b/issues/comments/99 -f body=hi'
expect_blocked "a comment through the issues path" "$post" 'gh api repos/a/b/issues/5/comments -f body=hi'
expect_blocked "a review through GraphQL" "$post" "gh api graphql -f query='mutation { addPullRequestReview(input: {}) { clientMutationId } }'"
expect_allowed "a comment on a plain issue" 'gh api repos/a/b/issues/8/comments -f body=hi'
expect_allowed "a comment on my own through the issues path" 'gh api repos/a/b/issues/7/comments -f body=hi'
expect_allowed "a comment on my own with its output kept" 'gh pr comment > out.txt 7 -b hi 2> error.txt'
expect_allowed "a comment on my own after --" 'gh pr comment -b hi -- 7'
expect_allowed "a GraphQL question" "gh api graphql -f query='{ viewer { login } }'"
expect_allowed "a comment on my own branch" 'gh pr comment my-branch -b hi'
# shellcheck disable=SC2016 # the command is text here
expect_allowed "a comment on my own that names a commit" 'gh pr comment 7 -b "fixed 5 places in $(git rev-parse HEAD)"'
expect_allowed "reading comments with fields" 'gh api -X GET repos/a/b/pulls/5/comments -f per_page=100'
expect_allowed "a comment on my own" 'gh pr comment 7 --body "fixed in 5 places"'
expect_allowed "a reply through the API on my own" 'gh api repos/a/b/pulls/7/comments/9/replies -f body=hi'
expect_allowed "a comment the person said yes to" 'KC_POST_APPROVED=1 gh pr comment 5 -b hi'
expect_allowed "reading comments" 'gh api repos/a/b/pulls/5/comments --paginate'
: > "$GH_LOG"
run_hook 'gh pr comment --repo a/b 7 -b hi' > /dev/null
if grep -q 'pr view 7 --repo a/b' "$GH_LOG"; then echo "ok   the named repo is asked"; else echo "FAIL the named repo is asked"; failures=$((failures + 1)); fi

names="names a private term"
expect_allowed "a push with no list of names" 'git push'
printf '# customers\nAcme Hotels\n\n' > "$KC_CLIENT_TERMS"
echo "a neutral line" > "$repo/notes.md"
git -C "$repo" add -A
git -C "$repo" commit -qm "Add notes"
expect_allowed "a push that names nobody" 'git push'
echo "Seen at acme hotels." >> "$repo/notes.md"
git -C "$repo" commit -qam "More notes"
git clone -q "$work_dir/origin" "$work_dir/clean" 2> /dev/null
git -C "$work_dir/clean" remote set-url --push origin https://github.com/a/clean.git
git -C "$work_dir/clean" fetch -q "$repo" main:named
git clone -q "$repo" "$work_dir/my shop" 2> /dev/null
git -C "$work_dir/my shop" remote set-url --push origin https://github.com/a/shop.git
git -C "$work_dir/my shop" update-ref -d refs/remotes/origin/main
git -C "$repo" remote add secret https://github.com/a/secret.git
expect_blocked "a push that names a customer" "$names" 'git push -u origin HEAD'
expect_blocked "a push from another folder" "$names" "git -C $repo push" /
expect_blocked "a push after a cd" "$names" "cd $repo && git push" /
expect_blocked "a push from a folder with a space in its name" "$names" "cd \"$work_dir/my shop\" && git push" /
# shellcheck disable=SC2016 # the command is text here
expect_blocked "a push from a folder held in a variable" "$names" "place=$repo; "'cd "$place" && git push' /
# shellcheck disable=SC2016 # the command is text here
expect_blocked "a push from a folder that cannot be told" "cannot tell which folder" 'cd "$(mktemp -d)" && git push'
HOME=$work_dir expect_blocked "a push from a folder in the home folder" "$names" 'cd ~/shop && git push' /
expect_blocked "a push from a folder named from here" "$names" 'cd shop && git push' "$work_dir"
expect_blocked "a push from an escaped folder name" "$names" 'git -C my\ shop push' "$work_dir"
# shellcheck disable=SC2016 # the command is text here
expect_blocked "a push from an exported folder" "$names" "export place=$repo; "'cd "$place" && git push' /
# shellcheck disable=SC2016 # the command is text here
expect_blocked "a push from below a folder that cannot be told" "cannot tell which folder" 'cd "$(mktemp -d)" && cd shop && git push' "$work_dir"
expect_blocked "a push after a cd in a substitution" "$names" "head=\$(cd $work_dir/clean && git rev-parse HEAD); git push"
expect_allowed "a fetch" 'git fetch'
expect_allowed "a push that only pretends" 'git push --dry-run'
expect_allowed "deleting a remote branch from a named one" 'git push origin :old'
expect_allowed "a push to a private remote named by a flag" 'git push --repo=secret'
expect_blocked "a push with git's own flags" "$names" 'git --no-pager -c a.b=c push'
expect_blocked "a push after one for another folder" "$names" "git -C $work_dir/clean push && git push"
expect_blocked "a push after a cd in a shell of its own" "$names" "(cd $work_dir/clean && git push); git push"
expect_blocked "a push of another branch" "$names" 'git push origin named' "$work_dir/clean"
expect_blocked "a push of another branch under a new name" "$names" 'git push origin +named:other' "$work_dir/clean"
expect_blocked "a push of every branch" "$names" 'git push --all' "$work_dir/clean"
expect_allowed "a push of a clean branch" 'git push origin HEAD' "$work_dir/clean"
expect_allowed "deleting a remote branch" 'git push origin :named' "$work_dir/clean"
expect_allowed "a push to a remote on this computer" "git push $work_dir/origin HEAD"
expect_allowed "a push to a private remote" 'git push secret'
expect_blocked "a push that names the public remote" "$names" 'git push https://github.com/a/shop.git HEAD'
echo PRIVATE > "$GH_VISIBILITY"
expect_allowed "a push to a private repo" 'git push'
rm "$GH_VISIBILITY"
expect_blocked "a push when the lookup fails" "$names" 'git push'
echo PUBLIC > "$GH_VISIBILITY"
git -C "$repo" reset -q --hard origin/main
git -C "$repo" commit -q --allow-empty -m "Fix for Acme Hotels"
expect_blocked "a commit message that names a customer" "$names" 'git push'
git -C "$repo" reset -q --hard origin/main
expect_blocked "a commit and push in one command" "$names" 'git commit --allow-empty -m "Fix for Acme Hotels" && git push'
echo "Seen at Acme Hotels" > "$repo/new.md"
expect_blocked "a new file committed and pushed in one command" "$names" 'git add -A && git commit -m "Add notes" && git push'
expect_allowed "a push beside a new file it does not hold" 'git push'
rm "$repo/new.md"
expect_blocked "a title that names a customer" "$names" 'gh pr create --title "Fix for Acme Hotels" --body x'
echo "Asked by Acme Hotels" > "$repo/body.md"
expect_blocked "a text file that names a customer" "$names" 'gh pr edit 7 --body-file body.md'
expect_blocked "a review file sent through the API" "$names" 'KC_POST_APPROVED=1 gh api repos/a/b/pulls/5/reviews --input body.md'
expect_blocked "a comment file sent through the API" "$names" 'gh api repos/a/b/pulls/7/comments -F body=@body.md'
# shellcheck disable=SC2016 # the command is text here
expect_blocked "a text file read into the command" "$names" 'gh pr edit 7 --body "$(cat body.md)"'
expect_blocked "a GraphQL comment that names a customer" "$names" "KC_POST_APPROVED=1 gh api graphql -f query='mutation { addComment(input: {body: \"Acme Hotels\"}) { clientMutationId } }'"
expect_allowed "a search for a customer" 'gh search prs "Acme Hotels"'
expect_allowed "a text for a private repo named by its short flag" 'gh pr edit 7 -R=a/secret --body-file body.md'
expect_allowed "a text for a private repo named by its link" 'gh pr edit https://github.com/a/secret/pull/7 --body-file body.md'
expect_blocked "an issue that names a customer" "$names" 'gh issue create --title x --body-file body.md'
expect_allowed "a text for a named private repo" 'gh pr edit 7 --repo a/secret --body-file body.md'
expect_allowed "a longer word that holds a name" 'gh pr edit 7 --body "acme hotelsy"'
expect_allowed "a commit, which stays here" 'git commit -m "Acme Hotels"'

: > "$GH_LOG"
expect_allowed "any other command" 'npm test'
[ ! -s "$GH_LOG" ] || { echo "FAIL another command asks GitHub"; failures=$((failures + 1)); }

[ "$failures" -eq 0 ] || { echo "$failures failed"; exit 1; }
echo "all passed"
