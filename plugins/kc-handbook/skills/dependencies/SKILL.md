---
name: dependencies
description: "Dependency conventions for manifests (package.json, Gemfile, pyproject.toml, go.mod, Cargo.toml, Package.swift, etc.): ask before adding, health checks, exact versions, lockfiles, version catalog. Use when adding, upgrading or removing a dependency, or reviewing a manifest change."
user-invocable: false
paths:
  - "**/package.json"
  - "**/Gemfile"
  - "**/pnpm-workspace.yaml"
  - "**/requirements.txt"
  - "**/pyproject.toml"
  - "**/go.mod"
  - "**/Cargo.toml"
  - "**/*.podspec"
  - "**/Package.swift"
---

# Dependencies

## Review checklist

- Code is cheap; maintenance is not. Prefer the platform over a package, and a well-established package over rolling your own.

- [ ] Tick every box for each construct you add or change. Report each: PASS, FAIL (file:line) or N/A (why).

- [ ] §DP1 **Ask before adding a dependency.** Never add one as a side effect of another task.
- [ ] §DP2 Check and state, before installing: healthy download volume, a release in the last six months, more than one maintainer.
- [ ] §DP3 Nothing single-maintainer or freshly published for anything touching auth, crypto, networking, or file handling.
- [ ] §DP4 No new dependency for something the standard library, the framework, or an existing dependency already does. Check what is already installed first.
- [ ] §DP5 Exact versions, lockfile committed. Never pin to a floating latest.
- [ ] §DP6 Check how the repo manages versions before adding anything: a monorepo with a catalog or a shared manifest has one place versions are declared, and adding to the wrong one silently diverges.
- [ ] §DP7 Removing an unused dependency is a change worth making on its own, not a side quest inside a feature.
