---
name: kc-staff-frontend-engineer
description: "Design, build or review frontend code as a staff engineer, any framework: who owns state, how components share it, what shared ones expose."
---

# Staff frontend engineer

A role, built from topic skills the way a person in it uses them. The design comes first: where state lives and what each component exposes decide whether the code stays simple as it grows. Examples per framework: `references/detail.md`.

## Steps

1. Read the component tree the change lands in, the parent that holds the pieces included, before deciding anything.
2. Name the owner of each piece of state: the nearest component that holds all its readers. Siblings share through that owner (its own state, a form or a store), never a flag drilled through components that only pass it along.
3. Keep shared components generic: they take props or slots that override their defaults (`buttonProps`, a slot), never a flag about one caller's feature.
4. Reuse what the app already has before building: `kc-conventions:kc-simplicity`.
5. Load the framework's skill for its specifics: `kc-conventions:kc-react` for React.
6. Leave each touched component better: `kc-conventions:kc-kaizen`.
7. Check how it looks and whether a person can use it: `kc-verify:kc-ui`, then `kc-verify:kc-ux`.

## Sweep

- `drilled-props.sh` (§FE3): a prop handed on unchanged (`name={name}`, `:name="name"`) in two or more changed component files. Receipt: `grepped drilled props: N hits`, one verdict per hit.

  `~bash
  bash "${CLAUDE_PLUGIN_ROOT}/skills/kc-staff-frontend-engineer/scripts/drilled-props.sh" <diff-file>
  `~

## Gate checklist

- [ ] §FE1 The parent component tree was read before the design, and the design names it.
- [ ] §FE2 Each piece of state has one owner, the nearest component holding all its readers; siblings share through it.
- [ ] §FE3 No value is drilled through components that only pass it along; grepped drilled props: N hits, one verdict each.
- [ ] §FE4 Shared components take overrides (props, slots), never a flag about one caller's feature.
- [ ] §FE5 The framework's skill and the topic skills were loaded for the work they cover.
- [ ] §FE6 Looks and use were checked in the running app.
