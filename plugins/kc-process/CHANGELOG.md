# Changelog

## 1.5.1

- New `go-ahead.sh`: `show` lists everything that would stop the commit before the person looks, `ship` turns one typed yes into the commit, push and pull request commands, never a merge
- New `run-once.sh` skips a command that already passed on the same content
- New `self-correct-record.sh reviewed-push` prints the newest pushed content with a clean record, so a later push is reviewed from there
- `self-correct-record.sh check` keeps a record across a release bump (version lines and `CHANGELOG.md`)
- `approve prose` is now `approve the new rule`; every approval phrase is plain words
- `guard-batched-wait.sh` refuses any wait over 10 minutes, not only a CI watch, leaves background commands and options named timeout alone, and reads a long command in a fraction of a second
- Guards read what a command does: text it prints, writes or searches for is not a command unless something in the call could run it, and `/reload-plugins` in a question is not a path
- `check-reply-sources.sh` notes a command handed over right after a block, and a yes asked for before `go-ahead.sh show`

## 1.0.1

- `self-correct-record.sh write` refuses without `<pass>/kaizen.txt`: the receipt line `grepped unit surface growth: N hits` and a verdict for each unit `kc-engineer`'s `touched-units.sh` lists for round 1's diff

## 1.0.0

- Created from `kc-conventions` and `kc-gates`: `do-a-task`, `self-correct`, `ready-for-human-review`, `look-back`, `clean-up`, `delegate` and `init`; the records and receipts (`self-correct-record`, `ready-receipt`, `change-class`, `feedback-ledger`, `branch-skip`, `approvals-needed`, `task-claims`), the guards and reminders that hold the order of work, the cost scripts, `install-rules.sh` and the always-on rules
- The pointer rule `kc-conventions.md` is `kc-process.md`; `.kc-conventions-version` is `.kc-process-version`; `KC_CONVENTIONS_AUTO_INSTALL` is `KC_PROCESS_AUTO_INSTALL`
- Skills lose the `kc-` prefix: `kc-gates:kc-self-correct` is now `kc-process:self-correct`
- Depends on `kc-engineer`, `kc-reviewer` and `kc-qa` ^1.0.0
