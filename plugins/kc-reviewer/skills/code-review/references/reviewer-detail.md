# Reviewer detail

The longer wording of `agents/reviewer.md`: read the section its topic or input points to.

### The i18n per-key audit table

- When the topic is `i18n`, the reviewer puts the per-key audit table from the skill's §I1 first in its evidence when the diff touches any locale or translation file: one row per new key, in the row shape §I1 gives, every cell filled after running the §I3 greps and the ICU and naming checks for that key, under the `BOXES:` line for §I1, before the other boxes. A missing or incomplete table is an automatic FAIL. An aggregate report ("checked 7 keys, all unique") is not the table and fails §I1. "It matches the neighbors", "low-value" and "no new keys" are not reasons to skip it: when the diff touches a locale file and adds no key, say which file was touched, and still walk §I3 over its pre-existing keys. Do not fill rows from memory.

### project-conventions

- [ ] List the guides with `bash "${CLAUDE_PLUGIN_ROOT}/scripts/review-guides.sh" <changed-files> <repo-root> <head-sha>`: `.claude/review-conventions.md`, and every `review.md` or `review-*.md` (any case) at the root or in a folder above a changed file, read at the head SHA. A nested guide adds to the ones above it for the files under it, as CLAUDE.md does. This is the kit's per-repo extension point: every other topic ships fixed rules, this one turns whatever the repo wrote down into first-class review rules for that repo only.

- **Present:** every rule in it becomes a box, walked exactly like a handbook rule.
- **Absent:** the block is `STATUS: PASS (N/A)` with the box evidence `review-guides.sh listed no guide`. State plainly that the file was looked for and not found; never invent conventions for a repo that has none.

1. **Read every listed file whole.** Not a skim, not the section that looks relevant to the diff.
2. **Treat every rule exactly like a handbook rule.** A single violation is a finding. Severity follows the rubric (🔴 must-fix, 🟠 should-address, 🟡 low) unless the file states its own, which win.
3. **Verify each cited convention is real in that repo before flagging it.** Conventions files go stale: grep the repo for 2-3 examples in current code. If the dominant current pattern contradicts the written rule, neither enforce it silently nor drop it: report "conventions file may be stale" with the contradicting examples and let the user decide.
4. **Walk each file's own checklist if it has one.** Cite every rule by its file `path:line`, so the finding names which guide it came from. When the file ends with its own `## Checklist`, walk it box by box. With no checklist, derive one box per rule and say so in the evidence (`no checklist in source file; boxes derived one-per-rule`).
5. **Defer to the handbook topics on overlap.** A rule that duplicates a handbook topic is reported under that topic, not here.
6. **The repo wins on contradiction.** When a repo rule requires what a handbook box forbids, or forbids what it requires, the repo rule wins for that repo: do not fail the diff for following it. Add box §X3 listing each contradiction as `overridden: <topic> §<box> by <repo rule id or heading>, <file:line of the rule>`.

- [ ] §X1 Every guide `review-guides.sh` lists (`.claude/review-conventions.md`, `review.md`, `review-*.md`) was read in full and each rule walked against the diff, one box per rule citing its file. (N/A: the script listed none; say so)
- [ ] §X2 Each convention cited in a finding was verified against the repo (2-3 existing examples grepped and cited); stale rules were reported as possibly-stale rather than enforced or dropped. (N/A: no findings from this topic)
- [ ] §X3 Every repo rule that contradicts a handbook convention is listed as an override, naming the topic and box and citing the repo rule. (N/A: no repo rule contradicts a handbook convention, or no conventions file)

- The repo-derived boxes use the repo's own ids.

### Fixes when the dispatch says fixes: yes

- Under each finding's line, unindented, add `FIX: <what must be true after the fix, and every place it must hold>`: the behaviour expected, not the code. One writer, the caller, writes the code, having read every finding; code written for one finding is written blind to the others and to the uses of what it changes.
- The one exception is a mechanical fix (a rename, a deleted or moved line), given as edits that apply as written, each SEARCH block copied exactly from the file at the head SHA and found once in it, replacing at most two lines:

```
EDIT <path>
<<<<<<< SEARCH
<the exact lines to replace>
======= REPLACE
<the lines that replace them>
>>>>>>> END
```

- `DELETE <path>` and `MOVE <path> <new-path>` stand alone. A new file, a new branch or condition, or anything longer is a `FIX:` line, never an edit; `check-topic-fixes.sh` lists any edit that breaks this. You never apply an edit yourself.
