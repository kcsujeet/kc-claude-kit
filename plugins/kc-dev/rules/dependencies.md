---
paths:
  - "**/package.json"
  - "**/Gemfile"
  - "**/pnpm-workspace.yaml"
  - "**/requirements*.txt"
  - "**/pyproject.toml"
  - "**/go.mod"
  - "**/Cargo.toml"
  - "**/Package.swift"
  - "**/*.podspec"
---
# Dependencies

- Ask before adding a dependency, and never add one as part of another task.
- First check that the language, the framework or something installed cannot already do it.
- Tell the person its downloads, last release and number of maintainers. Nothing new or single-maintainer for sign-in, encryption, network or files.
- Pin exact versions and commit the lockfile.
- Declare the version where the repo keeps versions, such as a workspace catalog.
