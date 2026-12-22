# kc-process:look-back detail

### Full wording before the steps rewrite

- The whole `SKILL.md` body as it was, moved verbatim (headings two levels down). Read the part a step or box points to.

### Look back, then write the lessons


#### Procedure

1. **Check the previous batch is live.** An agreed lesson is not done until it is live, so first check that the previous batch's lesson pull requests merged. One closed unmerged put its rules in front of no one.
2. **Note feedback as it arrives, write no rule yet.** Act on each correction, review comment and QA finding in the work. A lesson written mid-task is often widened, merged or contradicted by the next piece of feedback, and writing it pulls the task off course.
3. **Start once the task is handed off** (your own pull request merged or with its reviewer), without being asked. Until the look-back is done it is the first thing listed whenever the person asks what is next, and it stays on the visible task list until `feedback-ledger.sh check` passes. kc-process reminds after a command that merges or approves a pull request, and also when the person says one was merged or approved or a command's output shows it, since that often happens outside the session. A look-back run at an earlier hand-off (when the pull request went to review) does not cover feedback that arrived after it: run it again over the later feedback.
4. **Reviewing someone else's work ends the same way,** once the review closes (approved, merged or dropped). Your own misses across its rounds are the feedback: a finding the author fixed in the one place it named, a suggestion that caused a later round's finding, a gap a later round found that an earlier one could have.
5. **Start from a list, not from memory.** Recall keeps the corrections that stood out and drops the rest, the same miss as a review that never lists its units. Run kc-process' `feedback-ledger.sh list <transcript> | feedback-queue.sh annotate --transcript <transcript>` (`~/.claude/projects/<working directory, / as ->/<session id>.jsonl`). It lists every message the person typed, every answer they gave, every call they rejected or interrupted and every message another session relayed. A queued item ends with its verdict and reason (`feedback-queue.sh`), and one added from outside is listed too, so nothing is judged twice.
6. **Give each item one verdict in the look-back ledger** (`lookback-feedback.tsv`, always kept, never blocks): a lesson and the rule id it became (a lesson is a check that blocks the mistake: the lesson pull request adds or changes a script, hook, test, eval, CI workflow or lint rule; there is no prose-only verdict, so a lesson no check can hold is not written as a rule); already covered, with why it was still missed and what catches it now; a one-off call; or not feedback. Run `feedback-ledger.sh check`, which fails on an item with no verdict, on a lesson whose rule the lesson pull request does not add, and on a lesson whose pull request adds or changes no check file. An item covered by a rule that was still missed usually means the rule needs a box or a trigger, which is itself a lesson.
   - Each lesson line (and a `covered` line whose catch is `lesson:`) carries tab-separated tagged fields, and the check fails on a missing one: `class:<one sentence naming the class of mistake>`, `examples:<a>; <b>` (two or more unlike cases), `must-not-fire:<a case the rule must leave alone>` (or `none, applies to all <reason>`; a bare `none` fails), `mechanism:<check|guard|path-rule|skill|always-on>` (the layer ladder below), `why-not-higher:<why no higher layer holds it>` (unless the mechanism is `check`) and `proof:<test, eval, script or box id>`. In a public repo whose hand-off checklist says `public: true`, the diff must also name none of the private client terms in `~/.claude/kc-client-terms.txt`.
   - Run it as `feedback-ledger.sh check --repo <checkout> --base <ref>` on every lesson pull request, so each lesson line carries `held-by:<test file>[::<case>]`: the check runs that test at HEAD (must pass) and again with the lesson's non-test changes reverted (must fail), so a test that still passes without the change holds nothing.
7. **The bar for a lesson** (and for any follow-up work the work produced: fail-safe findings a review pass left open, a fix for what a fix introduced, friction with your own tools): it came from the person, a human reviewer or real harm (not from your own reviews or tools on your own change), happened twice or once at real cost, is smaller than the problem, and no rule already says it (when one does, widen that one). The rest gets its verdict and stops there.
8. **Loop-stop rule.** When the thing to fix came from your last fix, or findings stop shrinking between rounds, stop and say so: every round on new code finds something in it.
9. **Write the lessons as one batch,** after the list is judged, not one pull request per comment.

#### Placing a lesson by layer

- [ ] Put a lesson at the first layer that holds it, and write prose last: a lesson that could be a check but is written as text is the miss, so each lesson's ledger line names the check, or says why none can hold it.


1. **A check:** a lint rule, type, test or script with a helpful error. It fails without the lesson, so nothing relies on being remembered.
2. **A guard:** a hook or script that runs at the moment of action. It holds only where every way in passes it: a CI check the default branch requires before merge, and a local hook for commits made straight to that branch. Examples: a size budget in CI on a branch that merges with red checks; a clone that commits to the main branch and never runs CI.
3. **A path-scoped rule:** loads only when the files it covers are opened.
4. **A skill:** a procedure or recipe, loaded when its description matches.
5. **An always-on line:** only a short must, naming no skill that starts a task: the skill's own description says when to use it. Always-on text is paid for by every session.

#### Placing a lesson by purpose

- [ ] After the layer, pick the home by what each skill is for: read the candidate's description, and put the lesson only where that description already covers it. A rule in a skill whose purpose it is not dilutes the skill, and the next reader looks for it elsewhere.

1. **How to work, how code should be, or how to check it?** Order of steps, asking and delegating go to the workflow skills; what code looks like goes to a topic skill; how to verify goes to the verify skills.
2. **At which stage would it have been caught?** Before code, while writing, in review, at hand-off or after: the skill that owns that stage.
3. **How wide is it?** Any language: a generic skill. One discipline (frontend, backend, security): that discipline's skill. One framework: the framework's skill, only when it truly is about that framework.
4. **Does the home's description cover it?** If the description would have to change to fit the lesson, it is the wrong home: find the right one, or propose a new skill.
5. **Which way does the reference point?** A lesson that has a skill name another (a step naming its workflow, a sibling naming a sibling) closes a cycle; put the pointer in the parent that orders them instead.
6. **A role or a topic?** A role skill (a staff frontend engineer) is built from topic skills (a framework, simple code, naming, looks and usability) and loads them, as a person in that role uses those skills. A topic skill stands alone and never points up to a role.
7. **One codebase only?** It goes in that repo's files (`CLAUDE.md`, `.claude/review-conventions.md`), never in a portable skill.
8. **Two lessons?** Two homes, each naming the other.

- What not to do, each from one look-back:

- A rule about where interface state lives, proposed for the generic design-step skill, then the framework skill, then the file-placement skill: three homes whose purpose it was not, before a role skill for frontend engineering was named.
- A "leave every touched file better" rule put in the task-assessment skill, whose purpose is understanding the task before any code.
- Two related lessons, one about code and one about the habit behind it, merged into one rule with one home.
- A framework skill given a pointer up to the role skill that uses it: the arrow runs from the role to the framework, never back.
- One habit wired into a workflow, a role and a review step at once, three paths to one skill in a single flow; the role that owns it loads it, and the workflow picks the role.

#### Examples

- The loop: a lesson pull request whose review left fail-safe findings, fixed in a second pull request whose review found defects in those fixes, then a third built from friction met while running the second's checks.
- A look-back that listed the agent's own slips and none of the QA report's rows.
- A look-back that kept the two corrections that came with an explanation and dropped the one-word ones ("no", "why?").
- A look-back that missed a rejected tool call that redirected the whole approach.

#### Checklist

- The ledger folder carries a ticked copy of this list as `checklist.md` (each box `- [x] §LBn ...`), as a record: no push, PR or merge waits on it. The ledger (`lookback-feedback.tsv`) is always kept and updated and never blocks. The look-back is a task under the edit guard: `guard-shape.sh` refuses every edit on the look-back branch until the ledger holds `approved<TAB><the person's typed words>` naming the look-back ("approve the look-back"), judged by `feedback-ledger.sh approval`; words that approved a shape or plan never open it.

- [ ] §LB1 The lesson's class is named without the instance's code tokens: no backticked word, identifier, unit or file name from the feedback item or the fix. Held by `feedback-ledger.sh check`.
- [ ] §LB2 The ledger line climbs a ladder: `ladder:<instance> -> <mechanism> -> <class>`, asking at each step what other mistakes that step would catch. Held by `feedback-ledger.sh check`.
- [ ] §LB3 Three or more unlike examples, from different areas and none sharing a token with the instance, each held as a test fixture.
- [ ] §LB4 An existing rule, script or box whose purpose covers the lesson was widened before a new one was added (name it in the PR description), or the description says why none could be.
- [ ] §LB5 The check catches the class, not only the token that bit: fixtures from unlike areas pass and fail it, the instance's own case is one of them, and the ledger line's `must-not-fire:` names a case it must leave alone (a rule "every PR carries a video", said about a UI change, must not fire on a PR with no UI change), or says `none, applies to all <reason>`.
- [ ] §LB6 A correction, or something about the codebase written down nowhere, became one imperative line describing the correct behaviour, in the repo file that acts on it: how to write, run or test code there in its `CLAUDE.md` (or the instructions file it uses); what a review there should flag or accept in `.claude/review-conventions.md` (graded by kc-reviewer:code-review's project-conventions topic; a rule a review can check goes here, since nothing grades `CLAUDE.md`; create it when missing); what a pull request must carry before hand-off in `.claude/hand-off-checklist.md` (graded by kc-process:ready-for-human-review).
- [ ] §LB7 The line is specific to that repo: general advice belongs in the portable rules, written by their maintainer; others use `~/.claude/CLAUDE.md`. A procedure, not a rule, belongs in a skill and the project file only links to it.
- [ ] §LB9 Each lesson sits in the skill whose description covers it (`home:`, `purpose:`), or a new one; a topic never names a role. Held by `feedback-ledger.sh check`, `check-skill-composition.sh`.
- [ ] §LB8 Those lines were written in the look-back with the task's other lessons and mentioned in the summary; auto memory already records corrections and preferences, so only what it would not derive is written down.