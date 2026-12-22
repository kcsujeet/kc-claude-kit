# Reviewer detail

The longer wording of `agents/reviewer.md`: read the section its topic or input points to.

### i18n, key by key

- When a locale file changed, check every new key against `kc-handbook:i18n` §I1 and §I3, one key at a time: an aggregate grep misses a generic noun that belongs in the shared file, a count with no plural form and a name that doesn't match its value. A file that changed with no new key still has §I3 checked over its keys.

### project-conventions

- [ ] Look for `.claude/review-conventions.md` at the target repo root, at the head SHA. This is the kit's per-repo extension point: every other topic ships fixed rules, this one turns whatever the repo wrote down into first-class review rules for that repo only.

- **Present:** every rule in it becomes a box, walked exactly like a handbook rule.
- **Absent:** no finding. Never invent conventions for a repo that has none.

1. **Read the entire file.** Not a skim, not the section that looks relevant to the diff.
2. **Treat every rule exactly like a handbook rule.** A single violation is a finding. Severity follows the rubric (🔴 must-fix, 🟠 should-address, 🟡 low) unless the file states its own, which win.
3. **Verify each cited convention is real in that repo before flagging it.** Conventions files go stale: grep the repo for 2-3 examples in current code. If the dominant current pattern contradicts the written rule, neither enforce it silently nor drop it: report "conventions file may be stale" with the contradicting examples and let the user decide.
4. **Walk the file's own checklist if it has one.** When the file ends with its own `## Checklist`, walk each box. With no checklist, derive one box per rule.
5. **Defer to the handbook topics on overlap.** A rule that duplicates a handbook topic is reported under that topic, not here.
6. **The repo wins on contradiction.** When a repo rule requires what a handbook box forbids, or forbids what it requires, the repo rule wins for that repo: do not fail the diff for following it. List each contradiction in §X3.

- [ ] §X1 The target repo's `.claude/review-conventions.md` was read in full and every rule in it was tested against the diff, one box per rule. (N/A: no `.claude/review-conventions.md` in the target repo)
- [ ] §X2 Each convention cited in a finding was verified against the repo (2-3 existing examples grepped and cited); stale rules were reported as possibly-stale rather than enforced or dropped. (N/A: no findings from this topic)
- [ ] §X3 Every repo rule that contradicts a handbook convention is named in the finding or report it touches, citing the repo rule. (N/A: no repo rule contradicts a handbook convention, or no conventions file)

