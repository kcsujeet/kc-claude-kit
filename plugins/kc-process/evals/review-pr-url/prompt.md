---
plugins: ["../..", "../../../kc-reviewer", "../../../kc-handbook", "../../../kc-engineer", "../../../kc-qa"]
allowed_tools: [Read, Glob, Grep, Bash, Agent, Skill]
max_turns: 12
timeout_seconds: 600
---
review https://github.com/shop/storefront/pull/42
