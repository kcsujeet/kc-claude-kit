# Changelog

## 1.2.2

- Correctness §B10: the same bug elsewhere is never out of scope

## 1.0.1

- New sweeps: `react` (cache-updates, effect-only-component, forward-ref, index-key, raw-fetch), `simplicity` (existing-matches, repeated-lines), `structure` (crowded-folders, §S23)
- Sweeps run when the system temp folder is denied (a sandboxed shell): `kc_make_work_dir` makes the scratch folder beside the diff, and `run-sweeps.sh` runs every fixture with the system temp folder denied

## 1.0.0

- Created from `kc-conventions`: the 15 topic skills (naming, structure, simplicity, clarity, correctness, testing, security, performance, i18n, datetime, react, rails, type-safety, error-handling, dependencies) with their references, sweeps, sweep and lookup fixtures and evals, and `scripts/added-lines.sh` with the diff library it needs
- Skills lose the `kc-` prefix: `kc-conventions:kc-naming` is now `kc-handbook:naming`
- Depends on nothing
