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
  "pr view "*) echo someone ;;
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
git -C "$repo" config user.name t
git -C "$repo" config user.email t@example.test

run_hook() {
  jq -n --arg command "$1" --arg folder "${2:-$repo}" '{tool_input: {command: $command}, cwd: $folder}' |
    bash "$hook" | jq -r '.hookSpecificOutput | select(.permissionDecision == "deny") | .permissionDecisionReason'
}
blocked() {
  local reason
  reason=$(run_hook "$3" "${4:-$repo}")
  case "$reason" in *"$2"*) echo "ok   blocked: $1" ;; *) echo "FAIL not blocked: $1 (got '$reason')"; failures=$((failures + 1)) ;; esac
}
allowed() {
  local reason
  reason=$(run_hook "$2" "${3:-$repo}")
  if [ -z "$reason" ]; then echo "ok   allowed: $1"; else echo "FAIL blocked: $1 ($reason)"; failures=$((failures + 1)); fi
}

merge="merging a pull request needs"
blocked "a merge" "$merge" 'gh pr merge 5 --squash'
blocked "a merge after another command" "$merge" 'git fetch && gh pr merge 5'
blocked "a merge on its own line" "$merge" $'echo hi\ngh pr merge 5'
# shellcheck disable=SC2016 # the command is text here
blocked "a merge inside a substitution" "$merge" 'out="$(gh pr merge 5)"'
blocked "a merge inside a condition" "$merge" 'if gh pr merge 5; then echo ok; fi'
blocked "a merge through the API" "$merge" 'gh api -X PUT repos/a/b/pulls/5/merge'
blocked "a merge through a quoted API path" "$merge" 'gh api "repos/a/b/pulls/5/merge" --method PUT'
blocked "a merge of my own pull request" "$merge" 'gh pr merge 7'
allowed "a merge the person said yes to" 'KC_MERGE_APPROVED=1 gh pr merge 5'
allowed "cancelling a waiting merge" 'gh pr merge 5 --disable-auto'
allowed "asking whether it is merged" 'gh api repos/a/b/pulls/5/merge'
allowed "a text about merging" 'gh pr create --title "gh pr merge now" --body "then gh pr merge 5"'
allowed "a search for the words" "grep -rn 'gh pr merge' docs; git status"
allowed "a file that holds the words" $'cat > notes.md <<\'EOF\'\ngh pr merge 5\nEOF\ngit status'

post="posts on someone else's"
blocked "a comment on someone else's" "$post" 'gh pr comment 5 --body "hello there"'
blocked "a review of someone else's" "$post" 'gh pr review 5 --approve'
blocked "a comment by link" "$post" 'gh pr comment https://github.com/a/b/pull/5 -b hi'
blocked "a line comment through the API" "$post" 'gh api repos/a/b/pulls/5/comments -f body=hi'
blocked "a comment when the author cannot be read" "$post" 'gh pr comment 404 -b hi'
allowed "a comment on my own" 'gh pr comment 7 --body "fixed in 5 places"'
allowed "a reply through the API on my own" 'gh api repos/a/b/pulls/7/comments/9/replies -f body=hi'
allowed "a comment the person said yes to" 'KC_POST_APPROVED=1 gh pr comment 5 -b hi'
allowed "reading comments" 'gh api repos/a/b/pulls/5/comments --paginate'
: > "$GH_LOG"
run_hook 'gh pr comment --repo a/b 7 -b hi' > /dev/null
if grep -q 'pr view 7 --repo a/b' "$GH_LOG"; then echo "ok   the named repo is asked"; else echo "FAIL the named repo is asked"; failures=$((failures + 1)); fi

names="names a private term"
allowed "a push with no list of names" 'git push'
printf '# customers\nAcme Hotels\n\n' > "$KC_CLIENT_TERMS"
echo "a neutral line" > "$repo/notes.md"
git -C "$repo" add -A
git -C "$repo" commit -qm "Add notes"
allowed "a push that names nobody" 'git push'
echo "Seen at acme hotels." >> "$repo/notes.md"
git -C "$repo" commit -qam "More notes"
blocked "a push that names a customer" "$names" 'git push -u origin HEAD'
blocked "a push from another folder" "$names" "git -C $repo push" /
blocked "a push after a cd" "$names" "cd $repo && git push" /
echo PRIVATE > "$GH_VISIBILITY"
allowed "a push to a private repo" 'git push'
rm "$GH_VISIBILITY"
blocked "a push when the lookup fails" "$names" 'git push'
echo PUBLIC > "$GH_VISIBILITY"
git -C "$repo" reset -q --hard origin/main
git -C "$repo" commit -q --allow-empty -m "Fix for Acme Hotels"
blocked "a commit message that names a customer" "$names" 'git push'
blocked "a title that names a customer" "$names" 'gh pr create --title "Fix for Acme Hotels" --body x'
echo "Asked by Acme Hotels" > "$repo/body.md"
blocked "a text file that names a customer" "$names" 'gh pr edit 7 --body-file body.md'
allowed "a longer word that holds a name" 'gh pr edit 7 --body "acme hotelsy"'
allowed "a commit, which stays here" 'git commit -m "Acme Hotels"'

: > "$GH_LOG"
allowed "any other command" 'npm test'
[ ! -s "$GH_LOG" ] || { echo "FAIL another command asks GitHub"; failures=$((failures + 1)); }

[ "$failures" -eq 0 ] || { echo "$failures failed"; exit 1; }
echo "all passed"
