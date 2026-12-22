# Self-correct detail

The wording behind `SKILL.md`. Read the section a step or box points to.

## Before the review

- **The content is what is reviewed, not a commit.** `gather-review.sh --worktree` hashes the working tree through a temporary index and writes `TREE=` to `meta.env`. Uncommitted and untracked files are read; nothing is staged or committed. A `BASE_STALE=` line means gather again against the ref it names.
- **Size by script.** A repo lists more sensitive paths in `.claude/sensitive-paths.txt`, one extended regex per line.
- **Keep the pass folder** outside the repo: a file read under the repo loads a second copy of its rules.
- **The mutation sweep** runs before the reviewers are dispatched, in a throwaway checkout, only when `MUTATION=run`.

## The review

- **Skeptic first:** a deleted unit needs no review.
- **Sorting.** A finding that only refuses too much or fails safe, or was there before the change, is dropped with its reason or moved to named work. QA findings are settled the same way.
- A finding that reverses a call the repo already settled is handled as `kc-reviewer:code-review` says for contested calls.
- Don't rebase or reset while a review runs.

## The record

- `fixes.txt`, one tab-separated line per finding and per edit made after the review. `finding` is its number from `self-correct-record.sh findings --pass <pass>` (`1.7`, or `1.7,1.8 what was done`), or `new` and what asked for the edit:
  - `fixed<TAB>finding<TAB>test file[<TAB>file,file]`: the test changed since the first reviewed content; the fourth field names the other files edited.
  - `mechanical<TAB>finding[<TAB>file,file]`: a rename, deletion, move or comment.
  - `dismissed<TAB>finding<TAB>reason`: a rule or convention, `fails safe: <why>`, `pre-existing: <the check on the base>` or `not so: <what you read>`, never the plan.
  - `moved<TAB>finding<TAB>ticket or pull request`, `asked<TAB>finding<TAB>the person's words`.
  - `open<TAB>finding<TAB>checked: <what you read>; pick: <your answer>` while the person decides.
- A finding is pre-existing only when the base shows the same thing, and the reason names that check.
- A file or a kind of risk the reviewed change did not have is printed on the close: name it when you ask for the merge.
- A change of only the commit (a message amend, a rebase that leaves the tree alone) needs no new record.

## Later changes

- **Why one review:** a second read of fixes found little and cost as much as the first. A test holds each fix.
- **The two exceptions** are measured on the change since the last review: an added risk outside the fixes of reported findings, or more than 200 added lines that are not tests, documents, locale or generated files. A merge of the base is not an edit.
- **One full test run per content:** `run-once.sh` skips a run that already passed on the same content.
- **A changed screen** is tested on the screens `list-screens.sh` prints for the diff, and no other.
