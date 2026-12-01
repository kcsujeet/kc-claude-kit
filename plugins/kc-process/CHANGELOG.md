# Changelog

## 1.0.0

- Created from `kc-conventions` and `kc-gates`: `do-a-task`, `self-correct`, `ready-for-human-review`, `look-back`, `clean-up`, `delegate` and `init`; the records and receipts (`self-correct-record`, `ready-receipt`, `change-class`, `feedback-ledger`, `branch-skip`, `approvals-needed`, `task-claims`), the guards and reminders that hold the order of work, the cost scripts, `install-rules.sh` and the always-on rules
- The pointer rule `kc-conventions.md` is `kc-process.md`; `.kc-conventions-version` is `.kc-process-version`; `KC_CONVENTIONS_AUTO_INSTALL` is `KC_PROCESS_AUTO_INSTALL`
- Skills lose the `kc-` prefix: `kc-gates:kc-self-correct` is now `kc-process:self-correct`
- Depends on `kc-engineer`, `kc-reviewer` and `kc-qa` ^1.0.0
- Evals `review-pr-url` and `review-ticket-key`: a bare review request loads `kc-reviewer:code-review`
