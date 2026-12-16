# Changelog

## 1.2.1

- `check-claims` §CL7: after a block, try another allowed route before handing the person a command

## 1.0.3

- `kaizen`: `touched-units.sh` and `unit-surface-growth.sh` run when the system temp folder is denied (a sandboxed shell), making their scratch folder beside the diff. Needs `kc-handbook` ^1.0.1

## 1.0.1

- `kaizen`: `touched-units.sh` lists each changed file and each file its new lines import; box §KZ8 asks a verdict for each in `<pass>/kaizen.txt`

## 1.0.0

- Created from `kc-conventions`: `staff-frontend-engineer`, `staff-rails-engineer`, `assess`, `shape-the-change` (with its guard hook), `investigate` (with its guard hook), `check-claims` and `kaizen`
- Skills lose the `kc-` prefix: `kc-conventions:kc-assess` is now `kc-engineer:assess`
- Depends on `kc-handbook` ^1.0.0
