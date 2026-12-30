#!/usr/bin/env bash
# Tests hooks/guard-commands.sh: each of the four blocks holds, the person's yes lets it through, and a command that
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
  "pr view 41 --json headRefName"*) echo feature ;;
  "pr view 5"*headRefName*) echo part-5 ;;
  "pr view 11"*headRefName* | "pr view --json headRefName"*) echo part-1 ;;
  "pr view 13"*headRefName*) echo main ;;
  "pr view 404"*headRefName*) exit 1 ;;
  "pr view "*headRefName*) ;;
  "pr list "*"--base part-1 "* | "pr list "*"--base main "*) echo https://github.com/a/b/pull/12 ;;
  "pr list "*"--head has-pr "*) echo https://github.com/a/shop/pull/1 ;;
  "pr list "*"--head unknown "*) exit 1 ;;
  "pr list "*) ;;
  "api repos/"*"/stacks "*) cat "$GH_STACK_TOP" 2> /dev/null || true ;;
  "stack view --json") cat "$GH_STACK" 2> /dev/null || exit 1 ;;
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
export KC_CLIENT_TERMS=$work_dir/terms.txt GH_STACK=$work_dir/stack.json GH_STACK_TOP=$work_dir/stack-top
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
expect_blocked "a merge whose branch cannot be read" "cannot check whether" 'KC_MERGE_APPROVED=1 gh pr merge 404'
expect_blocked "a merge of a pull request held in an unknown variable" "cannot check whether" 'KC_MERGE_APPROVED=1 gh pr merge "$number"'
expect_allowed "the person's word lets an unreadable one land" 'KC_MERGE_APPROVED=1 KC_STACK_SPLIT=1 gh pr merge 404'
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
untold="cannot tell which pull request this is"
expect_blocked "a comment on each of a loop's numbers" "$post" 'for n in 5 6; do gh pr comment $n -b hi; done'
expect_blocked "a loop with one of someone else's" "$post" 'for n in 7 5; do gh pr comment "$n" -b hi; done'
expect_blocked "a loop with someone else's, through the API" "$post" 'for n in 7 5; do gh api repos/a/b/pulls/$n/comments -f body=hi; done'
expect_allowed "a loop over my own" 'for n in 7 7; do gh pr comment $n -b hi; done'
expect_allowed "a number set in the same command" 'n=7; gh pr comment $n -b hi'
expect_blocked "someone else's number set in the same command" "$post" 'n=5; gh pr comment ${n} -b hi'
expect_blocked "a loop over words that are not there to read" "$untold" 'for n in $(cat list.txt); do gh pr comment $n -b hi; done'
expect_blocked "a loop over files that are not named" "$untold" 'for n in *.txt; do gh pr comment $n -b hi; done'
expect_blocked "a number nothing sets" "$untold" 'gh pr comment $unset_number -b hi'
expect_blocked "a merge for each of a loop's numbers" "$merge" 'for n in 5 6; do gh pr merge $n; done'
expect_blocked "one of a loop's merges that heads a stack" "built on this one" 'for n in 5 11; do KC_MERGE_APPROVED=1 gh pr merge $n; done'
expect_blocked "a number that changes in a loop" "$post" 'n=7; for n in 5 6; do gh pr comment $n -b hi; done'
expect_blocked "a comment from a folder that cannot be told" "$post" 'cd "$(mktemp -d)" && gh pr comment my-branch -b hi'
expect_blocked "a text joined to its flag" "$post" 'gh pr comment 5 -bhi'
expect_blocked "a comment by the issue command" "$post" 'gh issue comment 5 --repo a/b -b hi'
expect_blocked "a comment by the issue command and a link" "$post" 'gh issue comment https://github.com/a/b/pull/5 -b hi'
expect_blocked "a comment while closing" "$post" 'gh pr close 5 --comment "not needed"'
expect_blocked "a comment while reopening" "$post" 'gh pr reopen 5 -c "still needed"'
expect_blocked "a comment after checking another one out" "$untold" 'gh pr checkout 5 && gh pr comment -b hi' "$work_dir/mine"
expect_blocked "a comment after a switch" "$untold" 'git switch other && gh pr comment -b hi' "$work_dir/mine"
expect_blocked "a comment whose number comes from a pipe" "$untold" 'echo 5 | xargs gh pr comment -b hi' "$work_dir/mine"
expect_blocked "a comment in a repo held in a variable" "$untold" 'gh api repos/$REPO/pulls/5/comments -f body=hi'
expect_allowed "a comment on the current branch's own" 'gh pr comment -b hi' "$work_dir/mine"
expect_allowed "closing without a word" 'gh pr close 5'
expect_allowed "a comment by the issue command on a plain issue" 'gh issue comment 8 --repo a/b -b hi'
expect_allowed "a comment on my own with >|" 'gh pr comment >| out.txt 7 -b hi'
expect_blocked "an edit of a comment by its id" "$untold" 'gh api -X PATCH repos/a/b/issues/comments/99 -f body=hi'
expect_blocked "a comment through the issues path" "$post" 'gh api repos/a/b/issues/5/comments -f body=hi'
expect_blocked "a review through GraphQL" "$untold" "gh api graphql -f query='mutation { addPullRequestReview(input: {}) { clientMutationId } }'"
for mutation in addComment updateIssueComment submitPullRequestReview updatePullRequestReview; do
  expect_blocked "a post by $mutation" "$untold" "gh api graphql -f query='mutation { $mutation(input: {}) { clientMutationId } }'"
done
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

# A pull request that changes code waits for a review and a try-out on record.
opened=$work_dir/opened
git clone -q "$work_dir/origin" "$opened" 2> /dev/null
git -C "$opened" config user.name t
git -C "$opened" config user.email t@example.test
git -C "$opened" switch -q -c feature
echo "a note" > "$opened/notes.md"
git -C "$opened" add -A
git -C "$opened" commit -qm "Add a note"
expect_allowed "a pull request with no code" 'gh pr create --fill' "$opened"
echo "export const total = 1" > "$opened/total.ts"
git -C "$opened" add -A
git -C "$opened" commit -qm "Add the total"
record=$(cd "$(dirname "$hook")/.." && pwd)/scripts/record-step.sh
both="no review and no try-out"
for command in 'gh pr create --fill' 'gh pr new -t x -b y' 'gh pr create --base main --head feature' 'gh pr create -B main -H me:feature' 'git push && gh pr create --fill'; do
  expect_blocked "no record: $command" "$both" "$command" "$opened"
done
expect_blocked "the message names the commands" "check-tried.sh" 'gh pr create --fill' "$opened"
expect_allowed "a dry run" 'gh pr create --dry-run --fill' "$opened"
expect_allowed "the help page of pr create" 'gh pr create --help' "$opened"
expect_allowed "steps the person said to skip" 'KC_STEPS_SKIPPED="they asked for a draft now" gh pr create --fill' "$opened"
expect_blocked "an empty reason" "$both" 'KC_STEPS_SKIPPED= gh pr create --fill' "$opened"
expect_allowed "a folder that is no repo" 'gh pr create --fill' "$work_dir/mine"
expect_blocked "a base that is not fetched" "nowhere is not here" 'gh pr create --base nowhere' "$opened"
git -C "$opened" update-ref refs/remotes/origin/release main
expect_blocked "a base only the remote has" "$both" 'gh pr create --base release' "$opened"
# record <reviewed|tried> <path>...: for the commit checked out, under no branch. BRANCH and SHA change that.
git -C "$opened" remote add upstream https://github.com/a/b.git
record_step() {
  local step=$1
  shift
  printf '%s\n' "$@" | bash "$record" "$step" "$opened" "${SHA:-$(git -C "$opened" rev-parse HEAD)}" "${BRANCH:-}"
}
# commit_file <path> <line>: adds the line to the file and commits it.
commit_file() {
  echo "$2" >> "$opened/$1"
  git -C "$opened" add -A
  git -C "$opened" commit -qm "Change $1"
}
record_step reviewed total.ts
BRANCH=elsewhere record_step reviewed total.ts
BRANCH=elsewhere record_step tried total.ts
expect_allowed "a commit this pull request adds counts under any branch" 'gh pr create --fill' "$opened"
: > "$opened/.git/kc-dev/tried"
expect_blocked "reviewed but not tried" "has no try-out on record" 'gh pr create --fill' "$opened"
record_step tried total.ts
expect_allowed "both on record for a commit of this branch" 'gh pr create --fill' "$opened"
commit_file total.ts "export const fixed = 2"
expect_allowed "a fix to a recorded file" 'gh pr create --fill' "$opened"
commit_file extra.ts "export const extra = 1"
expect_blocked "a file added after the review" "Not covered: extra.ts." 'gh pr create --fill' "$opened"
record_step reviewed extra.ts
record_step tried extra.ts
expect_allowed "recorded again" 'gh pr create --fill' "$opened"
for number in 1 2 3 4 5 6 7; do commit_file "part$number.ts" "export const part = 1"; done
expect_blocked "the message names five" "Not covered: part1.ts part2.ts part3.ts part4.ts part5.ts and 2 more." 'gh pr create --fill' "$opened"
record_step reviewed part{1,2,3,4,5,6,7}.ts
record_step tried part{1,2,3,4,5,6,7}.ts
git -C "$opened" rm -q part7.ts
git -C "$opened" commit -qm "Drop a part"
expect_allowed "a deleted file that was recorded" 'gh pr create --fill' "$opened"
git -C "$opened" switch -q -c removes main
commit_file legacy.rb "class Legacy; end"
git -C "$opened" update-ref refs/remotes/origin/with-legacy HEAD
git -C "$opened" switch -q -c removal
git -C "$opened" rm -q legacy.rb
git -C "$opened" commit -qm "Delete the legacy code"
expect_blocked "a change that only deletes code needs a review" "has no review on record" 'gh pr create --base with-legacy' "$opened"
git -C "$opened" switch -q feature

# A branch stacked on a reviewed one does not pass on its parent's records.
git -C "$opened" switch -q -c stacked
commit_file tax.ts "export const tax = 1"
expect_blocked "a stacked branch" "$both" 'gh pr create --base feature' "$opened"
record_step reviewed tax.ts
record_step tried tax.ts
git -C "$opened" commit -q --amend -m "Add tax, reworded"
expect_allowed "with no local branch of the head's name, the folder's own history counts" 'gh pr create --base feature --head nowhere' "$opened"
git -C "$opened" switch -q -c renamed
expect_blocked "another branch does not take them" "$both" 'gh pr create --base feature' "$opened"
git -C "$opened" switch -q stacked
: > "$opened/.git/kc-dev/reviewed"
: > "$opened/.git/kc-dev/tried"
BRANCH=stacked record_step reviewed tax.ts
BRANCH=stacked record_step tried tax.ts
git -C "$opened" commit -q --amend -m "Add tax, again"
expect_allowed "the branch's own records count after a rewrite" 'gh pr create --base feature' "$opened"
git -C "$opened" switch -q feature
git -C "$opened" branch -q -D stacked
git -C "$opened" switch -q -c stacked
commit_file tax.ts "export const tax = 2"
expect_blocked "a branch made again under the same name starts without them" "$both" 'gh pr create --base feature' "$opened"

# Work reviewed before its branch exists: on the default branch, or with no branch.
git -C "$opened" switch -q main
echo "export const early = 1" > "$opened/early.ts"
BRANCH=main record_step reviewed early.ts
BRANCH=main record_step tried early.ts
git -C "$opened" switch -q -c early
commit_file early.ts "// done"
expect_allowed "recorded on the default branch, then committed on a new one" 'gh pr create --fill' "$opened"
git -C "$opened" switch -q -c other-start main
commit_file start.ts "export const start = 1"
BRANCH=other-start record_step reviewed stacked.ts
BRANCH=other-start record_step tried stacked.ts
git -C "$opened" switch -q -c on-top
commit_file stacked.ts "export const onTop = 1"
expect_blocked "another feature branch's records never count that way" "$both" 'gh pr create --base other-start' "$opened"

# What cannot be read is refused.
git -C "$opened" switch -q -c untracked-records main
commit_file other.ts "export const other = 1"
expect_blocked "records of another branch" "$both" 'gh pr create --fill' "$opened"
for command in 'gh pr create --head "$(git branch --show-current)"' 'gh pr create --head "$b"' 'gh pr create --base "$BASE"' 'for b in $(cat l); do gh pr create --head $b; done'; do
  expect_blocked "unreadable: $command" "cannot read the branch named here" "$command" "$opened"
done
expect_blocked "a loop over written branches is checked" "$both" 'for b in untracked-records; do gh pr create --head $b; done' "$opened"
expect_blocked "a folder that cannot be told" "cannot tell which folder" 'cd "$(git rev-parse --show-toplevel)" && gh pr create --fill' "$opened"
for command in 'git switch -c fresh && gh pr create' 'git switch feature && gh pr create' 'git checkout feature && gh pr create' 'gh pr checkout 5 && gh pr create' 'gh stack up && gh pr create'; do
  expect_blocked "after a switch: $command" "switches branch before" "$command" "$opened"
done
expect_blocked "taking a file is no switch" "$both" 'git checkout HEAD -- other.ts && gh pr create --fill' "$opened"
expect_blocked "a head with no local branch is read from the folder" "$both" 'gh pr create --head never-fetched' "$opened"
git -C "$opened" update-ref refs/remotes/origin/pushed HEAD
git -C "$opened" switch -q main
expect_blocked "a head only the remote has" "$both" 'gh pr create --head pushed' "$opened"
git -C "$opened" switch -q -c fresh
echo "export const fresh = 1" > "$opened/fresh.ts"
expect_blocked "a commit in the same command counts the working tree" "Not covered: fresh.ts." 'git add -A && git commit -m x && git push && gh pr create --fill' "$opened"
record_step reviewed fresh.ts
record_step tried fresh.ts
expect_allowed "and passes once it is recorded" 'git add -A && git commit -m x && gh pr create --fill' "$opened"
rm "$opened/fresh.ts"

# Opening through the API.
git -C "$opened" switch -q untracked-records
for command in 'gh api repos/a/b/pulls -f title=x -f head=untracked-records -f base=main' 'gh api repos/a/b/pulls -f head=me:untracked-records -f base=main' \
  "gh api graphql -f query='mutation { createPullRequest(input: {baseRefName: \"main\", headRefName: \"untracked-records\"}) { clientMutationId } }'"; do
  expect_blocked "no record: $command" "$both" "$command" "$opened"
done
expect_blocked "an API call whose head is not written" "cannot read the branch named here" 'gh api repos/a/b/pulls --input "$payload"' "$opened"
expect_allowed "listing pull requests" 'gh api repos/a/b/pulls' "$opened"

# A stack is checked branch by branch, each against the one below it. Bottom: feature, recorded; top: stack-top.
: > "$opened/.git/kc-dev/reviewed"
: > "$opened/.git/kc-dev/tried"
git -C "$opened" switch -q feature
BRANCH=feature record_step reviewed total.ts extra.ts part{1,2,3,4,5,6}.ts
BRANCH=feature record_step tried total.ts extra.ts part{1,2,3,4,5,6}.ts
git -C "$opened" switch -q -c stack-top
commit_file top.ts "export const top = 1"
echo '{"trunk": "main", "branches": [{"name": "gone", "isMerged": true}, {"name": "feature"}, {"name": "stack-top"}]}' > "$GH_STACK"
expect_blocked "an untried branch on a reviewed one" "Not covered: top.ts." 'gh stack submit --auto' "$opened"
expect_blocked "and by its names" "Not covered: top.ts." 'gh stack link feature stack-top' "$opened"
expect_blocked "a pull request number gives its branch" "Not covered: top.ts." 'gh stack link 41 stack-top' "$opened"
BRANCH=stack-top record_step reviewed top.ts
BRANCH=stack-top record_step tried top.ts
expect_allowed "each branch recorded" 'gh stack submit --auto' "$opened"
expect_allowed "a stack skipped on the person's word" 'KC_STEPS_SKIPPED="their call" gh stack link feature unknown' "$opened"
git -C "$opened" switch -q -c has-pr
commit_file more.ts "export const more = 1"
expect_allowed "a branch that has a pull request is not asked about" 'gh stack link feature stack-top has-pr' "$opened"
expect_blocked "a branch whose pull requests cannot be asked" "one by one" 'gh stack link feature unknown' "$opened"
expect_blocked "a pull request number that cannot be read" "one by one" 'gh stack link 404 feature' "$opened"
git -C "$opened" switch -q -c above
commit_file above.ts "export const above = 1"
BRANCH=above record_step reviewed above.ts
BRANCH=above record_step tried above.ts
expect_allowed "only the branch's own files, against the one below it" 'gh stack link has-pr above' "$opened"
git -C "$opened" switch -q -c gone main
commit_file gone.ts "export const gone = 1"
git -C "$opened" switch -q above
echo '{"trunk": "main", "branches": [{"name": "gone", "isMerged": true}]}' > "$GH_STACK"
expect_allowed "a merged branch of the stack is left out" 'gh stack submit' "$opened"
rm "$GH_STACK"
expect_blocked "a stack that cannot be read" "cannot read the stack" 'gh stack submit' "$opened"
git -C "$opened" worktree add -q "$work_dir/opened-tree" stack-top
expect_allowed "a worktree reads the same records" 'gh pr create --base feature' "$work_dir/opened-tree"

# fresh_clone <name>: a clone on a branch "feature" with one code file, reviewed and tried. commit_file and record_step
# then work on it.
fresh_clone() {
  opened=$work_dir/$1
  git clone -q "$work_dir/origin" "$opened" 2> /dev/null
  git -C "$opened" config user.name t
  git -C "$opened" config user.email t@example.test
  git -C "$opened" switch -q -c feature
  commit_file total.ts "export const total = 1"
  record_step reviewed total.ts
  record_step tried total.ts
}

# Commits the same command brings in have no record.
fresh_clone brought
for command in 'git merge other' 'git cherry-pick other' 'git rebase main' 'git pull' 'git am fix.patch' 'git revert HEAD' \
  'git stash pop' 'git reset --hard other' 'gh stack sync'; do
  expect_blocked "$command before it" "brings in commits" "$command && gh pr create --fill" "$opened"
done
expect_blocked "and before a stack" "brings in commits" 'git merge other && gh stack link feature' "$opened"
expect_allowed "giving a merge up" 'git merge --abort && gh pr create --fill' "$opened"
expect_allowed "unstaging" 'git reset HEAD total.ts && gh pr create --fill' "$opened"
expect_allowed "a merge in another repo" "git -C $repo merge other && gh pr create --fill" "$opened"

# A file the command writes and commits has content no record has seen.
write_new=$'cat > new.ts <<\'EOF\'\nexport const n = 1\nEOF\ngit add -A && git commit -m new && gh pr create --fill'
expect_blocked "a file written by a heredoc" "Not covered: new.ts." "$write_new" "$opened"
for command in 'echo "export const total = 2" > total.ts' "sed -i '' s/1/2/ total.ts" 'cp notes.txt total.ts' 'echo x | tee total.ts'; do
  expect_blocked "written first: $command" "Not covered: total.ts." "$command && git commit -am two && gh pr create --fill" "$opened"
done
expect_allowed "a note and a file outside the repo" "echo hi > notes.md && echo hi > $work_dir/body.ts 2>&1 && git add -A && git commit -m n && gh pr create --fill" "$opened"
commit_file shapes.ts "export type Shape = string"
expect_blocked "code written over a file of types" "Not covered: shapes.ts." "echo 'export const shape = 1' > shapes.ts && git commit -am s && gh pr create --fill" "$opened"
expect_allowed "written with no commit" 'echo x > total.ts && gh pr create --fill' "$opened"

# Only a real switch of this repo is one.
echo note > "$opened/notes.md"
expect_allowed "taking a file back" 'git checkout notes.md && gh pr create --fill' "$opened"
expect_allowed "a checkout in another repo" "git -C $repo checkout main && gh pr create --fill" "$opened"
expect_blocked "a checkout of a branch" "switches branch" 'git checkout main && gh pr create --fill' "$opened"

# Another repo than the folder's cannot be judged from here.
for command in 'gh pr create --repo z/other --head feature' 'GH_REPO=z/other gh pr create --fill' 'gh api repos/z/other/pulls -f head=feature -f base=main'; do
  expect_blocked "another repo: $command" "no remote of" "$command" "$opened"
done
git -C "$opened" remote add upstream https://github.com/Z/Other.git
expect_allowed "a repo the folder has as a remote" 'gh pr create --repo z/other --head feature' "$opened"

# A failed git or awk is never "covered".
mkdir "$work_dir/failing"
printf '#!/bin/sh\ncase "$*" in *"$FAIL_ON"*) exit 2 ;; esac\nexec %s "$@"\n' "$(command -v git)" > "$work_dir/failing/git"
printf '#!/bin/sh\ncase "$*" in *"$FAIL_ON"*) exit 2 ;; esac\nexec %s "$@"\n' "$(command -v awk)" > "$work_dir/failing/awk"
chmod +x "$work_dir/failing/git" "$work_dir/failing/awk"
for failing in old-names /deleted /changed 'rev-list' 'ls-files' 'diff --name-only'; do
  FAIL_ON=$failing PATH=$work_dir/failing:$PATH expect_blocked "$failing fails" "cannot" 'git commit -am x && gh pr create --fill' "$opened"
done
FAIL_ON=merge-base PATH=$work_dir/failing:$PATH expect_blocked "merge-base fails" "cannot find where" 'gh pr create --fill' "$opened"
FAIL_ON='remote -v' PATH=$work_dir/failing:$PATH expect_blocked "the remotes cannot be read" "cannot read the remotes" 'gh pr create -R a/b --fill' "$opened"
FAIL_ON='log -p' PATH=$work_dir/failing:$PATH expect_blocked "what a push adds cannot be read" "private names are not checked" 'git push' "$repo"

# No default branch to compare with.
git init -q -b trunk "$work_dir/trunk"
git -C "$work_dir/trunk" -c user.name=t -c user.email=t@example.test commit -q --allow-empty -m base
expect_blocked "no base can be told" "Name it with --base" 'gh pr create --fill' "$work_dir/trunk"

# The trunk of a stack is origin's: the local one is often behind, with other people's files in between.
fresh_clone behind
git -C "$opened" switch -q -c theirs main
commit_file theirs.ts "export const theirs = 1"
git -C "$opened" update-ref refs/remotes/origin/main HEAD
git -C "$opened" switch -q -c mine
commit_file mine.ts "export const mine = 1"
record_step reviewed mine.ts
record_step tried mine.ts
expect_allowed "linking above a local trunk that is behind" 'gh stack link mine' "$opened"
echo '{"trunk": "main", "branches": [{"name": "mine", "isMerged": false}]}' > "$GH_STACK"
expect_allowed "submitting it" 'gh stack submit' "$opened"
rm "$GH_STACK"

# A first number that is a stack's: the new branch is compared with the top of that stack.
echo mine > "$GH_STACK_TOP"
git -C "$opened" switch -q -c onto
commit_file onto.ts "export const onto = 1"
expect_blocked "adding to a stack, unchecked" "Not covered: onto.ts." 'gh stack link 404 onto' "$opened"
record_step reviewed onto.ts
record_step tried onto.ts
expect_allowed "adding to a stack" 'gh stack link 404 onto' "$opened"
rm "$GH_STACK_TOP"

# A branch keeps what was recorded under the name it had.
fresh_clone renamed-clone
git -C "$opened" switch -q -c tmp main
commit_file kept.ts "export const kept = 1"
BRANCH=tmp record_step reviewed kept.ts
BRANCH=tmp record_step tried kept.ts
git -C "$opened" commit -q --amend -m "Reworded"
git -C "$opened" branch -m ENG-1
expect_allowed "after a rename" 'gh pr create --fill' "$opened"
git -C "$opened" branch tmp main
expect_blocked "not once the old name is another branch" "$both" 'gh pr create --fill' "$opened"

# On a detached head the folder's history stands in, for records under no branch only.
git -C "$opened" switch -q --detach main
commit_file loose.ts "export const loose = 1"
BRANCH=elsewhere record_step reviewed loose.ts
BRANCH=elsewhere record_step tried loose.ts
git -C "$opened" commit -q --amend -m "Reworded"
expect_blocked "another branch's records on a detached head" "$both" 'gh pr create --head x' "$opened"
BRANCH=main record_step reviewed loose.ts
BRANCH=main record_step tried loose.ts
git -C "$opened" commit -q --amend -m "Reworded again"
git -C "$opened" switch -q main
git -C "$opened" switch -q --detach ENG-1
git -C "$opened" switch -q --detach 'HEAD@{2}'
expect_blocked "nor the default branch's" "$both" 'gh pr create --head x' "$opened"

# A change too large for the environment.
fresh_clone large
(cd "$opened" && perl -e 'for (1 .. 6000) { open my $f, ">", sprintf("%s-%04d.ts", "n" x 200, $_) or die; print {$f} "export const n = 1\n" }')
git -C "$opened" add -A
git -C "$opened" commit -qm "Many files"
expect_blocked "6,000 files with no record" "$both" 'gh pr create --fill' "$opened"

: > "$GH_LOG"
expect_allowed "any other command" 'npm test'
[ ! -s "$GH_LOG" ] || { echo "FAIL another command asks GitHub"; failures=$((failures + 1)); }

while kill -0 "$endless_reader" 2> /dev/null && [ $((SECONDS - started)) -lt 12 ]; do sleep 1; done
if kill -KILL "$endless_reader" 2> /dev/null; then echo "FAIL the reader runs on for ever"; failures=$((failures + 1)); else echo "ok   the reader ends itself"; fi

[ "$failures" -eq 0 ] || { echo "$failures failed"; exit 1; }
echo "all passed"
