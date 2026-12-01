---
paths:
  - "**/*.{ts,tsx,js,jsx,mjs,cjs,rb,py,go,swift,kt,java,php,cs,rs}"
  - "**/{package.json,Gemfile,pnpm-workspace.yaml,requirements.txt,pyproject.toml,go.mod,Cargo.toml,Package.swift}"
---
# Conventions: load the skill before you do the thing

- Naming or renaming anything -> kc-handbook:naming
- Adding a helper, component, prop or abstraction -> kc-handbook:simplicity
- Adding, moving or exporting a file, function, hook or type -> kc-handbook:structure
- Writing tests or fixing a bug -> kc-handbook:testing
- Dates, times or timezones -> kc-handbook:datetime
- Translation keys or `t()` calls -> kc-handbook:i18n
- Handlers, auth, request input, secrets -> kc-handbook:security
- React components, hooks, forms, queries -> kc-handbook:react
- Rails models, controllers, jobs, migrations, specs -> kc-handbook:rails
- Queries, list endpoints, long lists, images -> kc-handbook:performance
- Conditions, loops, state, boundary data, bug hunting -> kc-handbook:correctness
- Ternaries, comments, casts, dense expressions -> kc-handbook:clarity
- Typed code that casts, silences a type error or parses input -> kc-handbook:type-safety
- Code that throws, catches, logs or returns an error -> kc-handbook:error-handling
- Adding, upgrading or removing a dependency -> kc-handbook:dependencies
