#!/usr/bin/env bash
# Tests hooks/guard-commands.sh: each of the three blocks holds, the person's yes lets it through, and a command that
# only mentions one is left alone.
# shellcheck disable=SC2016 # the commands are text here
set -euo pipefail

hook="$(cd "$(dirname "$0")/.." && pwd)/hooks/guard-commands.sh"
work_dir=$(cd "$(mktemp -d)" && pwd -P)
trap 'rm -rf "$work_dir"' EXIT
failures=0

# A stand-in for gh: pull request 7 is mine, every other is someone else's; the repo's visibility is a file.
mkdir -p "$work_dir/bin"
cat > "$work_dir/bin/gh" <<'GH'
#!/usr/bin/env bash
echo "$*" >> "$GH_LOG"
case "$*" in
  "pr view 5"*headRefName*) echo part-5 ;;
  "pr view 11"*headRefName* | "pr view --json headRefName"*) echo part-1 ;;
  "pr view 13"*headRefName*) echo main ;;
  "pr view 404"*headRefName*) exit 1 ;;
  "pr view "*headRefName*) ;;
  "pr list "*"--base part-1 "* | "pr list "*"--base main "*) echo https://github.com/a/b/pull/12 ;;
  "pr list "*) ;;
  "repo view "*defaultBranchRef*) echo main ;;
  "api user"*) echo me ;;
  "pr view 7 "*) echo me ;;
  "pr view 404 "*) exit 1 ;;
  "pr view my-branch "*) echo me ;;
  "pr view --json "*) case "$PWD" in */mine) echo me ;; *) echo someone ;; esac ;;
  "pr view "*) echo someone ;;
  "api repos/a/b/issues/7 "*) echo me ;;
  "api repos/a/b/issues/8 "*) echo "plain issue" ;;
  "api repos/a/b/issues/"*) echo someone ;;
  "repo view a/secret "* | "repo view https://github.com/a/secret.git "*) echo PRIVATE ;;
  "repo view "*) cat "$GH_VISIBILITY" 2> /dev/null || exit 1 ;;
esac
GH
chmod +x "$work_dir/bin/gh"
mkdir "$work_dir/mine"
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

# The reader ends itself: this one waits for input that never comes, and is looked at when the rest is done.
mkfifo "$work_dir/endless"
perl "$(dirname "$hook")/lib/read-commands.pl" / <> "$work_dir/endless" > /dev/null 2>&1 &
endless_reader=$!
started=$SECONDS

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
expect_blocked "a merge in backticks" "$merge" 'out=`gh pr merge 5`'
expect_blocked "a merge in a process substitution" "$merge" 'cat <(gh pr merge 5)'
expect_blocked "a merge in an eval" "$merge" 'eval "gh pr merge 5"'
expect_blocked "a merge cut over two lines" "$merge" $'gh pr \\\n  merge 5'
expect_blocked "a merge after a lone dollar sign" "$merge" 'echo "costs 5$" && gh pr merge 5'
expect_blocked "a merge through an API path with a slash in front" "$merge" 'gh api /repos/a/b/pulls/5/merge -X PUT'
echo 'mutation { mergePullRequest(input: {}) { clientMutationId } }' > "$repo/merge.graphql"
expect_blocked "a merge through a GraphQL file" "$merge" 'gh api graphql -F query=@merge.graphql'
rm "$repo/merge.graphql"
expect_blocked "a merge with a lowercase method" "$merge" 'gh api -X put repos/a/b/pulls/5/merge'
expect_blocked "a merge in a repo held in a variable" "$merge" 'R=$(cat repo.txt); gh api repos/$R/pulls/5/merge -X PUT'
expect_blocked "a merge through a GraphQL heredoc" "$merge" $'gh api graphql -f query="$(cat <<\'EOF\'\nmutation { mergePullRequest(input: {}) { clientMutationId } }\nEOF\n)"'
expect_blocked "a merge through GraphQL from stdin" "$merge" $'gh api graphql -F query=@- <<\'EOF\'\nmutation { mergePullRequest(input: {}) { clientMutationId } }\nEOF'
expect_blocked "a merge in a heredoc for a shell" "$merge" $'bash <<\'EOF\'\ngh pr merge 5\nEOF'
expect_allowed "a heredoc for a script file" $'bash run.sh <<\'EOF\'\ngh pr merge 5\nEOF'
expect_blocked "a merge after an escaped apostrophe" "$merge" $'git commit -m $\'don\\\'t\' && gh pr merge 5 && echo $\'won\\\'t\''
expect_blocked "a merge after an escaped apostrophe in a substitution" "$merge" $'x=$(echo $\'a)\\\'b\') && gh pr merge 5 --subject \'x\''
expect_blocked "a merge after a comment that ends in a backslash" "$merge" $'# note \\\ngh pr merge 5'
expect_blocked "a merge by the program's full path" "$merge" '/opt/bin/gh pr merge 5'
expect_allowed "a yes beside another variable" 'KC_MERGE_APPROVED=1 GH_TOKEN=$(gh auth token) gh pr merge 5'
expect_allowed "a yes given through env" 'env KC_MERGE_APPROVED=1 gh pr merge 5'
expect_blocked "a yes given to another command" "$merge" 'KC_MERGE_APPROVED=1 git fetch; gh pr merge 5'
expect_allowed "a longer text about merging" $'echo "run $(date)\ngh pr merge 5"'
expect_allowed "the help page" 'gh pr merge --help'
expect_allowed "a merge the person said yes to" 'KC_MERGE_APPROVED=1 gh pr merge 5'

# Pull requests built on each other land as one stack.
stack="built on this one (https://github.com/a/b/pull/12)"
expect_blocked "the first of a stack" "$stack" 'KC_MERGE_APPROVED=1 gh pr merge 11 --squash'
expect_blocked "the first of a stack, from its own branch" "$stack" 'KC_MERGE_APPROVED=1 gh pr merge --squash'
expect_blocked "the first of a stack, by its link" "$stack" 'KC_MERGE_APPROVED=1 gh pr merge https://github.com/a/b/pull/11'
expect_blocked "the first of a stack, through the API" "$stack" 'KC_MERGE_APPROVED=1 gh api -X PUT repos/a/b/pulls/11/merge'
expect_blocked "a whole stack with no yes" "$merge" 'gh stack merge 12 --squash --yes'
expect_blocked "a whole stack through the API" "$merge" 'gh api -X POST repos/a/b/pulls/12/merge-async'
expect_allowed "a whole stack the person said yes to" 'KC_MERGE_APPROVED=1 gh stack merge 12 --merge-method squash --yes'
expect_allowed "the help page of a stack merge" 'gh stack merge --help'
expect_allowed "looking at a stack" 'gh stack view'
expect_allowed "the first of a stack the person wants to land alone" 'KC_MERGE_APPROVED=1 KC_STACK_SPLIT=1 gh pr merge 11'
expect_allowed "the last of a stack" 'KC_MERGE_APPROVED=1 gh pr merge 5'
expect_allowed "a release from the default branch" 'KC_MERGE_APPROVED=1 gh pr merge 13'
expect_allowed "a merge from a fork's branch" 'KC_MERGE_APPROVED=1 gh pr merge 6'
expect_allowed "a merge whose branch cannot be read" 'KC_MERGE_APPROVED=1 gh pr merge 404'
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
expect_blocked "a comment on a number held in a variable" "$post" 'for n in 5 6; do gh pr comment $n -b hi; done'
expect_blocked "a number that changes in a loop" "$post" 'n=7; for n in 5 6; do gh pr comment $n -b hi; done'
expect_blocked "a comment from a folder that cannot be told" "$post" 'cd "$(mktemp -d)" && gh pr comment my-branch -b hi'
expect_blocked "a text joined to its flag" "$post" 'gh pr comment 5 -bhi'
expect_blocked "a comment by the issue command" "$post" 'gh issue comment 5 --repo a/b -b hi'
expect_blocked "a comment by the issue command and a link" "$post" 'gh issue comment https://github.com/a/b/pull/5 -b hi'
expect_blocked "a comment while closing" "$post" 'gh pr close 5 --comment "not needed"'
expect_blocked "a comment while reopening" "$post" 'gh pr reopen 5 -c "still needed"'
expect_blocked "a comment after checking another one out" "$post" 'gh pr checkout 5 && gh pr comment -b hi' "$work_dir/mine"
expect_blocked "a comment after a switch" "$post" 'git switch other && gh pr comment -b hi' "$work_dir/mine"
expect_blocked "a comment whose number comes from a pipe" "$post" 'echo 5 | xargs gh pr comment -b hi' "$work_dir/mine"
expect_blocked "a comment in a repo held in a variable" "$post" 'gh api repos/$REPO/pulls/5/comments -f body=hi'
expect_allowed "a comment on the current branch's own" 'gh pr comment -b hi' "$work_dir/mine"
expect_allowed "closing without a word" 'gh pr close 5'
expect_allowed "a comment by the issue command on a plain issue" 'gh issue comment 8 --repo a/b -b hi'
expect_allowed "a comment on my own with >|" 'gh pr comment >| out.txt 7 -b hi'
expect_blocked "an edit of a comment by its id" "$post" 'gh api -X PATCH repos/a/b/issues/comments/99 -f body=hi'
expect_blocked "a comment through the issues path" "$post" 'gh api repos/a/b/issues/5/comments -f body=hi'
expect_blocked "a review through GraphQL" "$post" "gh api graphql -f query='mutation { addPullRequestReview(input: {}) { clientMutationId } }'"
expect_allowed "a comment on a plain issue" 'gh api repos/a/b/issues/8/comments -f body=hi'
expect_allowed "a comment on my own through the issues path" 'gh api repos/a/b/issues/7/comments -f body=hi'
expect_allowed "a comment on my own with its output kept" 'gh pr comment > out.txt 7 -b hi 2> error.txt'
expect_allowed "a comment on my own after --" 'gh pr comment -b hi -- 7'
expect_allowed "a GraphQL question" "gh api graphql -f query='{ viewer { login } }'"
expect_allowed "a comment on my own branch" 'gh pr comment my-branch -b hi'
expect_allowed "a comment on my own that names a commit" 'gh pr comment 7 -b "fixed 5 places in $(git rev-parse HEAD)"'
expect_allowed "reading comments with fields" 'gh api -X GET repos/a/b/pulls/5/comments -f per_page=100'
expect_allowed "a comment on my own" 'gh pr comment 7 --body "fixed in 5 places"'
expect_allowed "a reply through the API on my own" 'gh api repos/a/b/pulls/7/comments/9/replies -f body=hi'
expect_allowed "a comment the person said yes to" 'KC_POST_APPROVED=1 gh pr comment 5 -b hi'
expect_allowed "reading comments" 'gh api repos/a/b/pulls/5/comments --paginate'
: > "$GH_LOG"
# expect_asked <name> <what gh is asked> <command>
expect_asked() {
  : > "$GH_LOG"
  run_hook "$3" > /dev/null
  if grep -qF -- "$2" "$GH_LOG"; then echo "ok   asked: $1"; else echo "FAIL not asked: $1 ($(cat "$GH_LOG"))"; failures=$((failures + 1)); fi
}
expect_asked "the named repo" 'pr view 7 --repo a/b' 'gh pr comment --repo a/b 7 -b hi'
expect_asked "the exported repo" 'pr view 7 --repo a/b' 'export GH_REPO=a/b; gh pr comment 7 -b hi'
expect_asked "the link's repo over the flag's" 'pr view 7 --repo a/b' 'gh pr comment https://github.com/a/b/pull/7 -R a/c -b hi'
expect_asked "the folder's own repo" 'pr view 7 --json' 'gh api repos/{owner}/{repo}/pulls/7/comments -f body=hi'

names="names a private term"
expect_allowed "a push with no list of names" 'git push'
printf '# customers\nAcme Hotels\nacme-hotels\n\n' > "$KC_CLIENT_TERMS"
echo "a neutral line" > "$repo/notes.md"
git -C "$repo" add -A
git -C "$repo" commit -qm "Add notes"
expect_allowed "a push that names nobody" 'git push'
echo "Seen at acme hotels." >> "$repo/notes.md"
git -C "$repo" commit -qam "More notes"
git clone -q "$work_dir/origin" "$work_dir/clean" 2> /dev/null
git -C "$work_dir/clean" remote set-url --push origin https://github.com/a/clean.git
git -C "$work_dir/clean" fetch -q "$repo" main:named
git clone -q "$work_dir/origin" "$work_dir/clean-hyphen" 2> /dev/null
git -C "$work_dir/clean-hyphen" remote set-url --push origin https://github.com/a/clean.git
git -C "$work_dir/clean-hyphen" switch -qc fix-acme-hotels
git clone -q "$repo" "$work_dir/my shop" 2> /dev/null
git -C "$work_dir/my shop" remote set-url --push origin https://github.com/a/shop.git
git -C "$work_dir/my shop" update-ref -d refs/remotes/origin/main
git -C "$repo" remote add secret https://github.com/a/secret.git
expect_blocked "a push that names a customer" "$names" 'git push -u origin HEAD'
expect_blocked "a push from another folder" "$names" "git -C $repo push" /
expect_blocked "a push after a cd" "$names" "cd $repo && git push" /
expect_blocked "a push from a folder with a space in its name" "$names" "cd \"$work_dir/my shop\" && git push" /
expect_blocked "a push from a folder held in a variable" "$names" "place=$repo; "'cd "$place" && git push' /
expect_blocked "a push from a folder that cannot be told" "cannot tell which folder" 'cd "$(mktemp -d)" && git push'
HOME=$work_dir expect_blocked "a push from a folder in the home folder" "$names" 'cd ~/shop && git push' /
expect_blocked "a push from a folder named from here" "$names" 'cd shop && git push' "$work_dir"
expect_blocked "a push from an escaped folder name" "$names" 'git -C my\ shop push' "$work_dir"
expect_blocked "a push from an exported folder" "$names" "export place=$repo; "'cd "$place" && git push' /
expect_blocked "a push from below a folder that cannot be told" "cannot tell which folder" 'cd "$(mktemp -d)" && cd tmp && git push' "$work_dir"
expect_blocked "a push after a cd in a substitution" "$names" "head=\$(cd $work_dir/clean && git rev-parse HEAD); git push"
expect_blocked "a push after a cd in another shell" "$names" "bash -c 'cd $work_dir/clean && ls'; git push"
expect_blocked "a push after popd" "$names" "pushd $work_dir/clean && ls && popd && git push"
expect_blocked "a push after a checkout" "$names" 'git checkout named && git push' "$work_dir/clean"
expect_blocked "a push after a merge" "$names" 'git merge named && git push origin HEAD' "$work_dir/clean"
expect_blocked "a push of a branch still to be made" "$names" 'git switch -c new && git push -u origin new'
expect_blocked "a branch name" "$names" 'git push origin HEAD:fix-acme-hotels' "$work_dir/clean-hyphen"
expect_blocked "the current branch's name" "$names" 'git push' "$work_dir/clean-hyphen"
git -C "$repo" config remote.pushDefault secret
expect_allowed "a push to the default push remote" 'git push'
git -C "$repo" config --unset remote.pushDefault
git -C "$repo" config branch.main.pushRemote secret
expect_allowed "a push to the branch's push remote" 'git push'
git -C "$repo" config --unset branch.main.pushRemote
git -C "$repo" config branch.main.remote secret
expect_allowed "a push to the branch's remote" 'git push'
git -C "$repo" config branch.main.remote origin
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
expect_blocked "a push when the lookup fails" "could not be asked" 'git push'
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
echo "neutral" > "$repo/Acme Hotels.md"
expect_blocked "a new file's name" "$names" 'git add -A && git commit -m "Add notes" && git push'
rm "$repo/Acme Hotels.md"
echo "a neutral line" > "$repo/kept.md"
git -C "$repo" add kept.md
git -C "$repo" commit -qm "Keep a file"
echo "Seen at Acme Hotels" >> "$repo/kept.md"
expect_blocked "an edit committed and pushed in one command" "$names" 'git commit -am "Edit" && git push'
git -C "$repo" checkout -q kept.md
git -C "$repo" switch -qc side
echo "one side" > "$repo/kept.md"
git -C "$repo" commit -qam "One side"
git -C "$repo" switch -q main
echo "other side" > "$repo/kept.md"
git -C "$repo" commit -qam "Other side"
git -C "$repo" merge -q side > /dev/null 2>&1 || true
echo "Both, for Acme Hotels" > "$repo/kept.md"
git -C "$repo" commit -qam "Bring both together"
expect_blocked "a name a merge adds" "$names" 'git push'
git -C "$repo" reset -q --hard origin/main
expect_blocked "a title that names a customer" "$names" 'gh pr create --title "Fix for Acme Hotels" --body x'
echo "Asked by Acme Hotels" > "$repo/body.md"
expect_blocked "a text file that names a customer" "$names" 'gh pr edit 7 --body-file body.md'
expect_blocked "a review file sent through the API" "$names" 'KC_POST_APPROVED=1 gh api repos/a/b/pulls/5/reviews --input body.md'
expect_blocked "a comment file sent through the API" "$names" 'gh api repos/a/b/pulls/7/comments -F body=@body.md'
expect_blocked "a text file read into the command" "$names" 'gh pr edit 7 --body "$(cat body.md)"'
expect_blocked "a GraphQL comment that names a customer" "$names" "KC_POST_APPROVED=1 gh api graphql -f query='mutation { addComment(input: {body: \"Acme Hotels\"}) { clientMutationId } }'"
expect_allowed "a search for a customer" 'gh search prs "Acme Hotels"'
expect_allowed "a text for a private repo named by its short flag" 'gh pr edit 7 -R=a/secret --body-file body.md'
expect_allowed "a text for a private repo named by its link" 'gh pr edit https://github.com/a/secret/pull/7 --body-file body.md'
cp "$repo/body.md" "$repo/my body.md"
cp "$repo/body.md" "$repo/price\$.md"
expect_blocked "a file named in escaped quotes" "$names" 'bash -c "gh pr edit 7 --body-file \"my body.md\""'
expect_blocked "a file with a dollar sign in its name" "$names" 'gh pr edit 7 --body-file "price$.md"'
HOME=$repo expect_blocked "a file in the home folder" "$names" 'gh pr edit 7 --body-file ~/body.md' /
expect_blocked "a file named by a variable" "$names" "d=$repo; "'gh pr edit 7 --body "$(cat "$d/body.md")"' /
expect_blocked "a text held in a variable" "$names" 'BODY=$(cat body.md); gh pr comment 7 --body "$BODY"'
expect_blocked "a file read with <" "$names" 'gh pr comment 7 -F - < body.md'
expect_blocked "a file read into the command with <" "$names" 'gh pr comment 7 -b "$(< body.md)"'
expect_blocked "a file that comes through a pipe" "$names" 'cat body.md | gh pr comment 7 -F -'
expect_blocked "a text the same command writes" "$names" 'echo "For Acme Hotels" > new.md && gh pr edit 7 --body-file new.md'
expect_blocked "a heredoc text" "$names" $'gh pr edit 7 --body-file - <<\'EOF\'\nFor Acme Hotels\nEOF'
expect_blocked "a GraphQL edit that names a customer" "$names" "gh api graphql -f query='mutation { updatePullRequest(input: {body: \"Acme Hotels\"}) { clientMutationId } }'"
expect_blocked "a file that is not there" "cannot read" 'gh pr edit 7 --body-file missing.md'
expect_allowed "a neutral text the same command writes" 'f=$(mktemp); echo hi > "$f"; gh pr edit 7 --body-file "$f"'
expect_allowed "a neutral text written with tee" 'echo hi | tee new.md; gh pr edit 7 --body-file new.md'
expect_blocked "a name split over two lines" "$names" $'gh pr edit 7 --body "For Acme Ho\\\ntels"'
expect_allowed "a text after another command read a file with a name" 'cat body.md; gh pr edit 7 --body "$(echo hi)"'
mkdir "$repo/acme hotels"
echo "A neutral text" > "$repo/acme hotels/neutral.md"
expect_allowed "a neutral file in a folder with a customer's name" 'gh pr edit 7 --body-file "acme hotels/neutral.md"'
expect_allowed "a text sent from a folder with a customer's name" 'cd "acme hotels" && gh pr create --title "Fix rounding" --body x'
expect_allowed "a text sent after a search for the name" 'grep -i "acme hotels" notes.md; gh pr create --title "Fix rounding" --body x'
expect_blocked "an issue that names a customer" "$names" 'gh issue create --title x --body-file body.md'
expect_allowed "a text for a named private repo" 'gh pr edit 7 --repo a/secret --body-file body.md'
expect_allowed "a longer word that holds a name" 'gh pr edit 7 --body "acme hotelsy"'
expect_allowed "a commit, which stays here" 'git commit -m "Acme Hotels"'

# expect_output <name> <pattern> <command> [<PATH>]: the hook's whole answer matches, so one answer and not two.
expect_output() {
  local answer
  answer=$(jq -n --arg command "$3" '{tool_input: {command: $command}, cwd: "/"}' | PATH=${4:-$PATH} "$BASH" "$hook" 2>&1 | jq -c .) || true
  if [[ "$answer" =~ ^$2$ ]]; then echo "ok   answered: $1"; else echo "FAIL answered: $1 ($answer)"; failures=$((failures + 1)); fi
}
warning='\{"systemMessage":"[^"]*not checked[^"]*"\}'
expect_output "one block for two merges" '\{"hookSpecificOutput":[^}]*\}\}' 'gh pr merge 5; gh pr merge 6'
mkdir "$work_dir/few" "$work_dir/broken"
for tool in cat dirname grep mktemp rm; do ln -s "$(command -v "$tool")" "$work_dir/few/$tool"; done
expect_output "a warning when jq and perl are missing" "$warning" 'gh pr merge 5' "$work_dir/few"
ln -s "$(command -v jq)" "$work_dir/few/jq"
expect_output "one warning when only perl is missing" "$warning" 'gh pr merge 5' "$work_dir/few"
rm "$work_dir/few/jq"
ln -s "$(command -v perl)" "$work_dir/few/perl"
expect_output "a warning when only jq is missing" "$warning" 'gh pr merge 5' "$work_dir/few"
expect_output "nothing for another command when jq is missing" '' 'ls -la' "$work_dir/few"
printf '#!/bin/sh\nexit 1\n' > "$work_dir/broken/perl"
chmod +x "$work_dir/broken/perl"
expect_output "a warning when the reader fails" "$warning" 'gh pr merge 5' "$work_dir/broken:$PATH"
mkdir "$work_dir/stand-in" "$work_dir/temporary"
printf '#!/bin/sh\nmkdir "%s/one" && echo "%s/one"\n' "$work_dir/temporary" "$work_dir/temporary" > "$work_dir/stand-in/mktemp"
chmod +x "$work_dir/stand-in/mktemp"
PATH=$work_dir/stand-in:$PATH run_hook 'gh pr view 5' > /dev/null
if [ -z "$(ls -A "$work_dir/temporary")" ]; then echo "ok   no temporary files stay"; else echo "FAIL temporary files stay"; failures=$((failures + 1)); fi

: > "$GH_LOG"
expect_allowed "any other command" 'npm test'
[ ! -s "$GH_LOG" ] || { echo "FAIL another command asks GitHub"; failures=$((failures + 1)); }

while kill -0 "$endless_reader" 2> /dev/null && [ $((SECONDS - started)) -lt 12 ]; do sleep 1; done
if kill -KILL "$endless_reader" 2> /dev/null; then echo "FAIL the reader runs on for ever"; failures=$((failures + 1)); else echo "ok   the reader ends itself"; fi

[ "$failures" -eq 0 ] || { echo "$failures failed"; exit 1; }
echo "all passed"
