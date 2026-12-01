---
paths:
  - "**/*.{ts,tsx,js,jsx,mjs,cjs,rb,py,go,swift,kt,java,php,cs,rs}"
  - "**/{package.json,Gemfile,pnpm-workspace.yaml,requirements.txt,pyproject.toml,go.mod,Cargo.toml,Package.swift}"
---
# Conventions: load the skill before you do the thing

- Naming or renaming anything -> kc-handbook:kc-naming
- Adding a helper, component, prop or abstraction -> kc-handbook:kc-simplicity
- Adding, moving or exporting a file, function, hook or type -> kc-handbook:kc-structure
- Writing tests or fixing a bug -> kc-handbook:kc-testing
- Dates, times or timezones -> kc-handbook:kc-datetime
- Translation keys or `t()` calls -> kc-handbook:kc-i18n
- Handlers, auth, request input, secrets -> kc-handbook:kc-security
- React components, hooks, forms, queries -> kc-handbook:kc-react
- Rails models, controllers, jobs, migrations, specs -> kc-handbook:kc-rails
- Queries, list endpoints, long lists, images -> kc-handbook:kc-performance
- Conditions, loops, state, boundary data, bug hunting -> kc-handbook:kc-correctness
- Ternaries, comments, casts, dense expressions -> kc-handbook:kc-clarity
- Typed code that casts, silences a type error or parses input -> kc-handbook:kc-type-safety
- Code that throws, catches, logs or returns an error -> kc-handbook:kc-error-handling
- Adding, upgrading or removing a dependency -> kc-handbook:kc-dependencies
