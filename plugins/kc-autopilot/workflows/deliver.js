export const meta = {
  name: 'deliver',
  description: 'Run each unit of an autopilot plan through engineer, review, persona QA and verification until clean, then open a ready PR',
  whenToUse: 'Started by /kc-autopilot:kc-run with the run directory; not run by hand',
  phases: [
    { title: 'Design', detail: 'engineer proposes, staff reviewer picks' },
    { title: 'Build', detail: 'engineer builds and fixes in the unit worktree' },
    { title: 'Review', detail: 'kc-reviewer reviewers plus lens reviewers, skeptics, triage' },
    { title: 'QA', detail: 'personas drive the running app; verifier confirms' },
    { title: 'Ship', detail: 'staff final check, push, ready PR, CI' },
  ],
}

const A = args
const CFG = A.config
const LIMITS = CFG.limits
// Review rounds in which minor findings may ride along with a serious one. A round with only
// minor findings never starts a fix; after these rounds each fix adds new code for the topics to
// nit, so a large unit would never run dry, and minor findings are listed in the PR instead.
const MINOR_FIX_ROUNDS = 2
const WORKERS = CFG.models.workers
const STAFF = CFG.models.staff
const SCRIPTS = `${A.plugin_root}/scripts`
const CONFIG_PATH = `${A.run_dir}/config.json`
// kc-reviewer:code-review's topics (plugins/kc-reviewer/skills/code-review/SKILL.md, Step 2).
// The bug topics go to two reviewers, the rest to one; a topic with no file it applies to (APPLIES) is left out.
const REVIEW_TOPICS = ['naming', 'clarity', 'structure', 'simplicity', 'datetime', 'react', 'rails', 'i18n', 'testing', 'correctness', 'project-conventions']
const LENSES = ['security', 'data', 'compatibility', 'concurrency', 'accessibility', 'observability', 'plan-fit', 'readability', 'simplicity',
  'type-safety', 'error-handling', 'performance', 'dependencies']
// The files a topic or lens can apply to. One with no such file in the diff is
// skipped without starting an agent; every other check always applies.
const APPLIES = {
  react: f => /\.(jsx|tsx)$/.test(f),
  rails: f => /\.(rb|rake)$|(^|\/)Gemfile(\.lock)?$|(^|\/)db\//.test(f),
  accessibility: f => /\.(jsx|tsx|vue|svelte|html?|erb|haml|slim|css|scss)$/.test(f),
  'type-safety': f => /\.(ts|tsx|mts|cts|swift|kt|kts|rs|go|cs|java)$/.test(f),
  dependencies: f => /(^|\/)(package(-lock)?\.json|pnpm-(lock|workspace)\.yaml|yarn\.lock|bun\.lockb?|Gemfile(\.lock)?|[^/]+\.(gemspec|podspec)|requirements[^/]*\.txt|pyproject\.toml|poetry\.lock|go\.(mod|sum)|Cargo\.(toml|lock)|Podfile(\.lock)?|Package\.(swift|resolved))$/.test(f),
}
const applies = (check, files) => !APPLIES[check] || files.some(APPLIES[check])
// A re-review of only the fix still runs these, whatever the last round found.
const ALWAYS_TOPICS = ['correctness', 'testing']
const ALWAYS_LENSES = ['security']

// ---------- schemas ----------
const str = { type: 'string' }
const strs = { type: 'array', items: str }
const OPS = { type: 'object', required: ['exit_code', 'output'], properties: { exit_code: { type: 'number' }, output: str } }
const ENGINEER = {
  type: 'object', required: ['status', 'summary'],
  properties: {
    status: { type: 'string', enum: ['proposal', 'done', 'plan-conflict', 'risky'] },
    approaches: { type: 'array', items: { type: 'object', required: ['summary', 'tradeoffs'], properties: { summary: str, files: strs, tradeoffs: str } } },
    recommendation: str, summary: str, commits: strs, notes: str,
  },
}
const DESIGN = {
  type: 'object', required: ['verdict', 'rationale', 'direction'],
  properties: { verdict: { type: 'string', enum: ['pick', 'rework'] }, approach_index: { type: 'number' }, rationale: str, direction: str },
}
const FINAL = {
  type: 'object', required: ['verdict', 'rationale'],
  properties: { verdict: { type: 'string', enum: ['approve', 'rework'] }, rationale: str, direction: str },
}
const FINDING = { type: 'object', required: ['location', 'scenario', 'severity'], properties: { location: str, scenario: str, consequence: str, severity: str, lens: str } }
const FINDINGS = { type: 'object', required: ['findings'], properties: { findings: { type: 'array', items: FINDING }, skipped: str } }
const PREP = {
  type: 'object', required: ['exit_code', 'head_sha', 'diff_file', 'changed_files', 'files', 'scope_fails', 'reviewer_lines'],
  properties: { exit_code: { type: 'number' }, output: str, head_sha: str, diff_file: str, changed_files: str, files: strs, scope_fails: strs, reviewer_lines: strs },
}
const REFUTES = {
  type: 'object', required: ['verdicts'],
  properties: { verdicts: { type: 'array', items: { type: 'object', required: ['index', 'refuted', 'reason'], properties: { index: { type: 'number' }, refuted: { type: 'boolean' }, reason: str } } } },
}
const TRIAGE = {
  type: 'object', required: ['fix', 'dismiss'],
  properties: { fix: { type: 'array', items: { type: 'object', required: ['finding', 'reason'], properties: { finding: str, reason: str } } },
    dismiss: { type: 'array', items: { type: 'object', required: ['finding', 'reason'], properties: { finding: str, reason: str } } } },
}
const QA = {
  type: 'object', required: ['bugs', 'covered', 'ran'],
  properties: { bugs: { type: 'array', items: { type: 'object', required: ['title', 'steps', 'expected', 'actual', 'evidence', 'script', 'severity'],
    properties: { title: str, steps: strs, expected: str, actual: str, evidence: str, script: str, severity: str } } }, covered: strs, not_covered: strs, ran: strs },
}
const VERDICT = {
  type: 'object', required: ['criteria', 'confirmed', 'dropped'],
  properties: {
    criteria: { type: 'array', items: { type: 'object', required: ['id', 'passes', 'evidence'], properties: { id: str, passes: { type: 'boolean' }, evidence: str } } },
    confirmed: { type: 'array', items: { type: 'object', required: ['title', 'steps', 'evidence', 'origin'], properties: { title: str, steps: strs, evidence: str, persona: str, origin: { type: 'string', enum: ['caused', 'pre-existing'] } } } },
    dropped: { type: 'array', items: { type: 'object', required: ['title', 'reason'], properties: { title: str, reason: str } } },
  },
}
const SHIP = { type: 'object', required: ['ci', 'body'], properties: { pr_url: { type: ['string', 'null'] }, body: str, stack: str, ci: { type: 'string', enum: ['pass', 'fail', 'none', 'skipped'] }, failures: str, notes: str } }

// ---------- one unit ----------
class Stop extends Error { constructor(status, reason) { super(reason); this.status = status } }

const NOT_CHECKED = 'not checked by verifier'

// Bundled scripts print one JSON line last; ops returns stdout and stderr
// together and may add a line of its own after it (seen: "exit=0"), so the
// last line that parses as a JSON object wins.
function lastLineJson(label, output) {
  for (const line of output.trim().split('\n').reverse()) {
    try {
      const value = JSON.parse(line)
      if (value && typeof value === 'object' && !Array.isArray(value)) return value
    } catch { /* not the JSON line */ }
  }
  throw new Stop('failed', `${label} printed no JSON: ${output}`)
}

// parallel() turns a throwing thunk into null, which would let a stage that
// died (budget spent, an agent that never ran) read as clean. settle() keeps
// each thunk's error and rethrows it, preferring blocked:budget.
async function settle(thunks) {
  const out = await parallel(thunks.map(thunk => async () => {
    try { return { value: await thunk() } } catch (error) { return { error } }
  }))
  const errors = out.map(o => (o ? o.error : new Stop('failed', 'a parallel task vanished'))).filter(Boolean)
  if (errors.length) throw errors.find(e => e.status === 'blocked:budget') || errors[0]
  return out.map(o => o.value)
}

// Progress survives a Stop, so the report can show blocked units' rounds and decisions.
async function deliverUnit(unit, baseBranch, parentPr) {
  const progress = { agents: 0, rounds: 0, decisions: [], branch: null, worktree: null }
  try { return await runUnit(unit, baseBranch, progress, parentPr) }
  catch (error) { error.progress = progress; throw error }
}

async function runUnit(unit, baseBranch, progress, parentPr) {
  const tag = unit.id
  const decisions = progress.decisions
  const note = (step, outcome, reason) => { decisions.push({ step, outcome, reason }); log(`${tag} ${step}: ${outcome}`) }
  // Cleanup (stopping the app) is exempt from the budget so a spent budget never leaves an app running.
  const call = async (prompt, opts, { cleanup = false } = {}) => {
    if (!cleanup && progress.agents >= LIMITS.max_agents_per_unit) throw new Stop('blocked:budget', `reached ${LIMITS.max_agents_per_unit} agent calls`)
    progress.agents += 1
    return agent(prompt, opts)
  }
  const ops = async (label, command, cwd, flags) => {
    const out = await call(`Run from ${cwd}:\n${command}\nScripts directory: ${SCRIPTS}`,
      { agentType: 'kc-autopilot:ops', model: WORKERS, effort: 'low', schema: OPS, label: `${tag} ${label}`, phase: 'Build' }, flags)
    if (!out) throw new Stop('failed', `ops ${label} returned nothing`)
    return out
  }
  // One retry for an agent that returned nothing; the caller decides what a second null means.
  const retryOnce = async (what, ask) => {
    const out = await ask(what)
    if (out) return out
    note(what, 'null', 'returned nothing; retrying once')
    return ask(`${what} retry`)
  }

  const personas = unit.contract.personas
  if (personas.length < LIMITS.qa_personas.min) throw new Stop('failed', `contract has ${personas.length} personas; qa_personas.min is ${LIMITS.qa_personas.min}`)

  const wt = await ops('worktree', `bash ${SCRIPTS}/worktree.sh create ${A.repo} ${A.run_id} ${unit.id} ${baseBranch} ${unit.contract.branch}`, A.repo)
  if (wt.exit_code !== 0) throw new Stop('failed', `worktree: ${wt.output}`)
  const { path: worktree, branch } = lastLineJson('worktree', wt.output)
  progress.worktree = worktree
  progress.branch = branch
  const state = `${A.run_dir}/${unit.id}`
  // This unit's own databases and services (launch.unit_env); every app or test command uses them.
  const unitEnv = (CFG.launch.unit_env || '').trim()
    .replaceAll('{port}', () => String(CFG.launch.ports.base + CFG.launch.ports.per_unit * unit.index))
    .replaceAll('{index}', String(unit.index))
  const envPrefix = unitEnv ? `env ${unitEnv} ` : ''
  const context = [
    `Worktree: ${worktree}`, `Branch: ${branch} (base ${baseBranch})`,
    `Plan: ${A.plan.title}. Goal: ${A.plan.goal}`, `Out of scope: ${A.plan.out_of_scope}`,
    `Cross-unit architecture (decided by the staff engineer): ${A.architecture}`,
    `Unit ${unit.id}: ${unit.title}. Scope: ${unit.scope}`,
    `Contract: ${JSON.stringify(unit.contract.criteria)}`,
    `Checks command: ${envPrefix}bash ${SCRIPTS}/run-checks.sh ${CONFIG_PATH} ${worktree}`,
    unitEnv && `Unit environment: start every command that runs the app, its tests or its database tools with \`env ${unitEnv}\`, so this unit uses its own databases and never another unit's.`,
    `Scripts directory: ${SCRIPTS}`,
  ].filter(Boolean).join('\n')
  const ctx = { unit, tag, worktree, baseBranch, state, context, call, ops, note, retryOnce }
  const engineer = async (mode, extra) => {
    const out = await call(`Mode: ${mode}\n${context}\n${extra || ''}`, { agentType: 'kc-autopilot:engineer', model: WORKERS, schema: ENGINEER, label: `${tag} engineer ${mode}`, phase: mode === 'propose' ? 'Design' : 'Build' })
    if (!out) throw new Stop('failed', `engineer ${mode} returned nothing`)
    if (out.status === 'plan-conflict') throw new Stop('blocked:plan-conflict', out.notes || out.summary)
    if (out.status === 'risky') throw new Stop('blocked:risky', out.notes || out.summary)
    return out
  }

  // Design check: engineer proposes, staff picks; one rework allowed. A proposal
  // with no approaches, or a pick of an approach that was not proposed, is a rework.
  let decision = null
  let direction = ''
  for (let attempt = 1; attempt <= 2 && !decision; attempt += 1) {
    const proposal = await engineer('propose', direction && `Staff direction for this proposal: ${direction}`)
    const approaches = proposal.approaches || []
    if (!approaches.length) {
      direction = 'Propose 2-3 genuinely different approaches; the last proposal had none.'
      note('design check', 'rework', 'engineer returned no approaches')
      continue
    }
    const verdict = await call(`Design check.\n${context}\nApproaches: ${JSON.stringify(approaches)}\nEngineer recommends: ${proposal.recommendation}`,
      { agentType: 'kc-autopilot:staff-reviewer', model: STAFF, schema: DESIGN, label: `${tag} design check ${attempt}`, phase: 'Design' })
    const picked = verdict && verdict.verdict === 'pick' ? approaches[verdict.approach_index] : undefined
    if (picked) {
      decision = { approach: picked, rationale: verdict.rationale, direction: verdict.direction }
      note('design check', `approach ${verdict.approach_index}`, verdict.rationale)
    } else {
      direction = !verdict ? 'no verdict returned'
        : verdict.verdict === 'pick' ? `${verdict.direction} (staff picked approach ${verdict.approach_index}, which was not proposed)`
        : verdict.direction
      note('design check', 'rework', direction)
    }
  }
  if (!decision) throw new Stop('blocked:no-approach', direction)

  await engineer('build', `Approach: ${JSON.stringify(decision.approach)}\nStaff direction: ${decision.direction}`)

  let pending = null
  let reviewLog = { fixed: [], dismissed: [], deferred_minor: [] }
  // Every earlier fix and dismissal, so later rounds do not reverse them without a new scenario.
  const history = []
  const qaLog = Object.fromEntries(personas.map(p => [p.name, { persona: p.name, confirmed: [], evidence: [] }]))
  // Confirmed bugs the verifier traced to the base branch, outside this unit's criteria.
  const qaPreexisting = []
  // Report problems left after one recheck, from the last review.
  let reviewProblems = []
  let criteria = []
  let finalRationale = ''
  let prUrl = null
  // null: review the whole diff. After review fixes: { base, topics, lenses }, a
  // re-review of only the fix commits, by the checks that found something.
  let focus = null
  const nextRound = (kind, items) => {
    if (kind !== 'review' && kind !== 'checks') focus = null
    progress.rounds += 1
    note(`round ${progress.rounds}`, kind, items.slice(0, 3).join('; '))
    if (progress.rounds > LIMITS.max_fix_rounds) throw new Stop('blocked:no-converge', `still failing after ${LIMITS.max_fix_rounds} rounds: ${kind}: ${items.join('; ')}`)
    pending = { kind, items }
  }

  while (true) {
    if (pending) await engineer('fix', `Fix these (${pending.kind}):\n- ${pending.items.join('\n- ')}`)
    pending = null

    const checks = await ops('checks', `${envPrefix}bash ${SCRIPTS}/run-checks.sh ${CONFIG_PATH} ${worktree}`, worktree)
    if (checks.exit_code !== 0) { nextRound('checks', [checks.output]); continue }

    const review = await reviewStage({ ...ctx, history, reviewRound: progress.rounds + 1, focus })
    reviewProblems = review.problems
    reviewLog.deferred_minor = (review.deferred || []).map(f => `${f.location} ${f.scenario}`)
    reviewLog.fixed.push(...review.fix.map(f => f.finding))
    reviewLog.dismissed.push(...review.dismiss)
    history.push(...review.fix.map(f => ({ round: progress.rounds + 1, decision: 'fixed', finding: f.finding, reason: f.reason })),
      ...review.dismiss.map(f => ({ round: progress.rounds + 1, decision: 'dismissed', finding: f.finding, reason: f.reason })))
    if (review.fix.length) {
      focus = review.headSha ? { base: review.headSha, ...review.next } : null
      nextRound('review', review.fix.map(f => `${f.finding} (${f.reason})`))
      continue
    }
    // A clean re-review of the fix is followed by one full review before QA.
    if (focus) { focus = null; continue }

    const verdict = await qaStage(ctx)
    criteria = contractResults(unit, verdict.criteria)
    // Only bugs this unit caused enter the fix loop; an unclassified bug counts as caused.
    const caused = verdict.confirmed.filter(b => b.origin !== 'pre-existing')
    for (const bug of verdict.confirmed.filter(b => b.origin === 'pre-existing')) {
      if (!qaPreexisting.some(p => p.title === bug.title)) qaPreexisting.push({ title: bug.title, steps: bug.steps, evidence: bug.evidence })
    }
    // Bugs confirmed in any round are what QA caught; the last round is clean by definition.
    for (const bug of caused) {
      const persona = bug.persona || 'unattributed'
      const entry = qaLog[persona] || (qaLog[persona] = { persona, confirmed: [], evidence: [] })
      entry.confirmed.push(bug.title)
      entry.evidence.push(bug.evidence)
    }
    const failing = criteria.filter(c => !c.passes).map(c => (c.evidence === NOT_CHECKED ? `${c.id} ${NOT_CHECKED}` : `${c.id} fails: ${c.evidence}`))
    const bugs = caused.map(b => `${b.title}: ${b.steps.join(' → ')} (evidence ${b.evidence})`)
    // A QA-driven fix is a decision later review rounds may not revert without a new scenario.
    history.push(...caused.map(b => ({ round: progress.rounds + 1, decision: 'fixed', finding: `QA: ${b.title}`, reason: `confirmed by the verifier (${b.persona || 'unattributed'}): ${b.steps.join(' → ')}` })))
    if (failing.length || bugs.length) { nextRound('qa', [...failing, ...bugs]); continue }

    const final = await call(`Final check.\n${context}\nGet the diff with: git -C ${worktree} diff ${baseBranch}...HEAD\nContract results: ${JSON.stringify(criteria)}\nDecision log: ${JSON.stringify(decisions)}`,
      { agentType: 'kc-autopilot:staff-reviewer', model: STAFF, schema: FINAL, label: `${tag} final check`, phase: 'Ship' })
    if (!final || final.verdict !== 'approve') { nextRound('staff', [final ? final.direction : 'final check returned nothing']); continue }
    finalRationale = final.rationale
    note('final check', 'approve', final.rationale)

    const result = unitResult(unit, progress.rounds, criteria, decision.rationale, finalRationale, reviewLog, { qa: Object.values(qaLog), preexisting: qaPreexisting, problems: reviewProblems }, decisions)
    const ship = await call(`Worktree: ${worktree}\nBranch: ${branch}\nBase: ${baseBranch}\nTitle: ${unit.contract.pr_title}\nScratch: ${state}\nScripts directory: ${SCRIPTS}\ndry_run: ${A.dry_run}\nparent_pr: ${parentPr || 'none'}\nDeferred minor items: ${JSON.stringify(result.review.deferred_minor)}`,
      { agentType: 'kc-autopilot:shipper', model: WORKERS, schema: SHIP, label: `${tag} ship`, phase: 'Ship' })
    if (!ship) throw new Stop('failed', 'shipper returned nothing')
    // Even a dry run must leave the PR body behind.
    if (!ship.body) throw new Stop('failed', `shipper rendered no PR body: ${ship.notes || 'no notes'}`)
    prUrl = ship.pr_url
    progress.pr_url = prUrl // a unit blocked later by CI still reports its open PR
    // Only a dry run may finish without a PR or without CI having run.
    if (!A.dry_run && (!prUrl || ship.ci === 'skipped')) throw new Stop('failed', `shipper opened no PR or skipped CI: ${ship.notes || 'no notes'}`)
    // CI that never finished is infrastructure, not something an engineer round can fix.
    if (ship.ci === 'fail' && (ship.failures || '').startsWith('CI did not finish')) throw new Stop('failed', ship.failures)
    if (ship.ci === 'fail') { nextRound('ci', [ship.failures || 'CI failed']); continue }
    note('ship', ship.ci, `${prUrl || 'dry run'}; stack ${ship.stack || 'none'}`)
    return { id: unit.id, status: 'done', pr_url: prUrl, stack: ship.stack || 'none', reason: '', result, ...progress }
  }
}

// Every contract criterion needs the verifier's own entry with passes === true;
// one the verifier left out fails as "not checked by verifier".
function contractResults(unit, checked) {
  const byId = Object.fromEntries(checked.map(c => [c.id, c]))
  return unit.contract.criteria.map(({ id, statement }) => (byId[id]
    ? { id, statement, passes: byId[id].passes === true, evidence: byId[id].evidence }
    : { id, statement, passes: false, evidence: NOT_CHECKED }))
}

// ---------- review: kc-reviewer + lenses, skeptics, triage ----------
// Returns {fix, dismiss, problems, deferred}: triage's verdict on every topic FAIL and
// surviving lens finding, the review's problems, and minor findings deferred to the PR.
async function reviewStage({ unit, tag, worktree, baseBranch, state, context, call, ops, note, retryOnce, history, reviewRound, focus }) {
  const earlier = history.length
    ? `Earlier review decisions (do not re-raise or reverse one unless you give a new concrete scenario it did not consider): ${JSON.stringify(history)}`
    : ''
  const reviewBase = focus ? focus.base : baseBranch
  const prep = await reviewPrep({ unit, tag, worktree, reviewBase, state, call, retryOnce, reviewRound, partial: !!focus })
  const files = prep.files || []
  const inFocus = (name, always, picked) => !focus || always.includes(name) || picked.includes(name)
  const reviewTopics = REVIEW_TOPICS.filter(t => inFocus(t, ALWAYS_TOPICS, focus ? focus.topics : []))
  const lensNames = LENSES.filter(l => inFocus(l, ALWAYS_LENSES, focus ? focus.lenses : []))
  for (const name of [...reviewTopics, ...lensNames].filter(n => !applies(n, files))) note(`${REVIEW_TOPICS.includes(name) ? 'topic' : 'lens'} ${name}`, 'skipped', 'no file it applies to in the diff')
  const topicsReview = () => codeReview({ tag, worktree, call, ops, note, prep, files, reviewTopics })
  // The repo's own review skills run beside the kit's topics, as lenses, every full review and
  // again on the fix when they found something.
  const repoSkills = CFG.review.skills.map(skill => `skill:${skill}`).filter(lens => !focus || focus.lenses.includes(lens))
  const lenses = [...lensNames.filter(l => applies(l, files)).map(lens => ({ lens, agentType: 'kc-autopilot:lens-reviewer' })),
    ...repoSkills.map(lens => ({ lens, agentType: 'kc-autopilot:lens-reviewer' })),
    ...(focus ? [] : CFG.review.extra_agents.map(type => ({ lens: type, agentType: type })))]
  const focusNote = focus ? `\nRe-review of the fix only: review the changes since ${focus.base} (git -C ${worktree} diff ${focus.base}...HEAD).` : ''
  // A full review asks each lens until it runs dry; a re-review of the fix asks once.
  const passes = focus ? 1 : 3
  const lensUntilDry = async ({ lens, agentType }) => {
    const found = []
    for (let round = 1; round <= passes; round += 1) {
      const out = await retryOnce(`lens ${lens} r${round}`, label => call(
        `Lens: ${lens}\n${context}\nBase: ${baseBranch}${focusNote}\nAlready reported (do not repeat): ${JSON.stringify(found.map(f => f.location + ' ' + f.scenario))}${earlier && `\n${earlier}`}`,
        { agentType, model: WORKERS, schema: FINDINGS, label: `${tag} ${label}`, phase: 'Review' }))
      if (!out) throw new Stop('failed', `lens ${lens} did not run`)
      if (out.skipped) note(`lens ${lens}`, 'skipped', out.skipped)
      const fresh = out.findings.filter(f => f.location && f.scenario)
      if (!fresh.length) break
      found.push(...fresh.map(f => ({ ...f, lens })))
    }
    return found
  }
  const [topicResult, ...lensResults] = await settle([topicsReview, ...lenses.map(l => () => lensUntilDry(l))])
  const lensFindings = lensResults.flat()

  // Two skeptics, each judging every serious lens finding at once, guard against
  // plausible-but-wrong ones; a finding is dropped only when both refute it.
  // Minor findings go straight to triage.
  const serious = f => f.severity === 'blocker' || f.severity === 'major'
  const toJudge = lensFindings.filter(serious)
  let judged = toJudge
  if (toJudge.length) {
    const votes = await settle([1, 2].map(n => () => call(
      `Try to refute each of these review findings. Read the code at ${worktree}. For each, return refuted=false only if you confirm the scenario really breaks; otherwise refuted=true with the reason.\nFindings: ${JSON.stringify(toJudge.map((f, index) => ({ index, ...f })))}`,
      { agentType: 'kc-autopilot:skeptic', model: WORKERS, schema: REFUTES, label: `${tag} skeptic ${n}`, phase: 'Review' })))
    if (votes.some(v => !v)) note('skeptics', 'null', 'a skeptic returned nothing; its votes count as not refuted')
    const refutations = index => votes.filter(v => v && v.verdicts.some(x => x.index === index && x.refuted)).length
    judged = toJudge.filter((f, index) => refutations(index) < 2)
  }
  const kept = [...judged, ...lensFindings.filter(f => !serious(f))]
  const problems = topicResult.reviewProblems
  const minor = f => f.severity === 'minor'
  // Minor findings never start a fix round on their own; they ride along with a
  // serious one in the first review rounds, and are listed in the PR otherwise.
  const deferMinor = reviewRound > MINOR_FIX_ROUNDS || [...topicResult.fails, ...kept].every(minor)
  const deferred = deferMinor ? [...topicResult.fails, ...kept].filter(minor) : []
  const fails = deferMinor ? topicResult.fails.filter(f => !minor(f)) : topicResult.fails
  const toTriage = deferMinor ? kept.filter(f => !minor(f)) : kept
  const headSha = prep.head_sha
  // The checks whose findings the fix answers; the re-review of the fix runs them again.
  const next = { topics: [...new Set(fails.map(f => f.lens).filter(l => REVIEW_TOPICS.includes(l)))], lenses: [...new Set(toTriage.map(f => f.lens).filter(l => LENSES.includes(l) || l.startsWith('skill:')))] }
  if (!fails.length && !toTriage.length) return { fix: [], dismiss: [], problems, deferred, headSha, next }

  const triage = await call(`Triage these findings for ${worktree}.\n${planSpecs(unit)}\nTopic FAILs: ${JSON.stringify(fails)}\nLens findings: ${JSON.stringify(toTriage)}${earlier && `\n${earlier}\nDismiss an item that only reverses an earlier decision, with reason "reverses round N decision without new scenario" (N from that decision).`}`,
    { agentType: 'kc-autopilot:triage', model: WORKERS, schema: TRIAGE, label: `${tag} triage`, phase: 'Review' })
  return { ...(triage || { fix: [...fails, ...toTriage].map(f => ({ finding: `${f.location} ${f.scenario}`, reason: 'triage returned nothing' })), dismiss: [] }), problems, deferred, headSha, next }
}

// What the plan fixes for this unit: names, signatures and files there are
// out of scope for topic-driven fixes (triage dismisses with "specified by plan").
function planSpecs(unit) {
  const brief = u => ({ id: u.id, title: u.title, scope: u.scope, criteria: u.contract.criteria.map(c => c.statement) })
  const dependents = A.units.filter(u => ancestors(u.id).has(unit.id)).map(brief)
  return [`Plan specifies (names, signatures and files here are not changed by a topic-driven fix; dismiss such a fix with reason "specified by plan"):`,
    `Cross-unit architecture: ${A.architecture}`, `This unit: ${JSON.stringify(brief(unit))}`,
    `Units that depend on this one: ${JSON.stringify(dependents)}`].join('\n')
}

// ---------- kc-reviewer, dispatched the way kc-reviewer:code-review does ----------
// Workflow agents cannot spawn agents, so the workflow runs kc-reviewer:code-review's
// orchestration itself (plugins/kc-reviewer/skills/code-review/SKILL.md): Step 1 gather + scope
// boxes, Step 2 one kc-reviewer:reviewer dispatch per reviewer in parallel, then
// check-review-round.sh on their verbatim reports, Step 4 aggregation.
const CR = () => A.code_review_root
const SEVERITY = { '🔴': 'blocker', '🟠': 'major', '🟡': 'minor' }

// The finding lines of a reviewer's report (REVIEW:/FINDINGS:), or null when it has no such shape.
function parseReport(text) {
  if (typeof text !== 'string' || !/^REVIEW: /m.test(text) || !/^FINDINGS:/m.test(text)) return null
  const lines = text.slice(text.search(/^FINDINGS:/m)).split('\n').map(l => l.trimEnd())
  // A marked line that is no finding bullet would drop out unread, so the report is asked for again.
  if (lines.some(l => /🔴|🟠|🟡/.test(l) && !/^- (?:🔴|🟠|🟡) +\S+:L?\d+/.test(l))) return null
  return lines.filter(l => l.startsWith('- ')).map(l => l.slice(2)).filter(f => !/^(none|n\/a)\.?$/i.test(f))
}

const locationOf = text => (text.match(/[\w./-]+\.[\w]+:L?\d+/) || [null])[0]

function toFail(line, reviewer) {
  const sev = Object.keys(SEVERITY).find(e => line.startsWith(e))
  const topic = (line.match(/:L?\d+\S* \(([\w-]+)\):/) || [])[1] || reviewer
  return { location: locationOf(line) || topic, scenario: `${topic}: ${line}`, severity: sev ? SEVERITY[sev] : 'major', lens: topic }
}

async function reviewPrep({ unit, tag, worktree, reviewBase, state, call, retryOnce, reviewRound, partial }) {
  if (!CR()) throw new Stop('failed', 'code_review_root missing from the workflow args')
  const outDir = `${state}/review/r${reviewRound}${partial ? '-fix' : ''}`
  const prep = await retryOnce('review prep', label => call(
    `You are kc-reviewer:code-review's orchestrator for Step 1 only (read ${CR()}/skills/code-review/SKILL.md, "Step 1: gather context").\n` +
    `1. Run exactly: cd ${worktree} && bash ${CR()}/scripts/gather-review.sh --branch ${reviewBase} --out-dir ${outDir}\n` +
    `2. Run exactly: cd ${worktree} && bash ${CR()}/scripts/select-topics.sh ${outDir}/review.diff ${outDir}/changed-files.txt ${worktree}\n` +
    `3. Read the diff it saved in full (in offset/limit chunks if it is 35KB or more) and each changed file at the head, then check §G2 against the stated purpose "${unit.title}: ${unit.scope}", §G4, §G5 (the goal in one line and one other way compared) and §G12.\n` +
    `Return exit_code (gather-review.sh's), output (its stdout and stderr), head_sha, diff_file and changed_files (HEAD_SHA, DIFF_FILE, CHANGED_FILES from its meta.env), files (the paths listed in CHANGED_FILES), and scope_fails (one line per box that fails, its id first; empty when none does), and reviewer_lines (select-topics.sh's "reviewer:" lines, verbatim).`,
    { agentType: 'kc-autopilot:review-prep', model: WORKERS, effort: 'low', schema: PREP, label: `${tag} ${label}`, phase: 'Review' }))
  if (!prep) throw new Stop('failed', 'kc-reviewer prep did not run')
  if (prep.exit_code !== 0) throw new Stop('failed', `kc-reviewer gather failed: ${prep.output || ''}`)
  if (!(prep.reviewer_lines || []).length) throw new Stop('failed', 'kc-reviewer prep returned no reviewer: lines')
  return { ...prep, out_dir: outDir }
}

async function codeReview({ tag, worktree, call, ops, note, prep, files, reviewTopics }) {
  const inputs = [`Head SHA: ${prep.head_sha}`, `Diff file: ${prep.diff_file}`, `Changed files: ${prep.changed_files}`, `Repo root: ${worktree}`].join('\n')
  const picked = reviewTopics.filter(t => applies(t, files))
  // Which reviewer takes which topic is select-topics.sh's call; only the topics picked here are kept.
  const reviewers = prep.reviewer_lines.map(line => line.match(/^reviewer: ([\w-]+): (\S+)/)).filter(Boolean)
    .map(([, name, topics]) => [name, topics.split(',').filter(t => picked.includes(t))])
    .filter(([, topics]) => topics.length)

  // A missing or shapeless report is retried once; twice fails closed.
  const runReviewer = async ([name, topics], extra = '', pass = '') => {
    for (const label of [`reviewer ${name}${pass}`, `reviewer ${name}${pass} retry`]) {
      const text = await call(`Reviewer: ${name}\nTopics: ${topics.join(',')}\n${inputs}${extra}`, { agentType: 'kc-reviewer:reviewer', model: WORKERS, label: `${tag} ${label}`, phase: 'Review' })
      const findings = parseReport(text)
      if (findings) return { name, topics, text: text.trim(), findings }
      note(`reviewer ${name}`, text ? 'malformed' : 'null', 'no report; retrying once')
    }
    throw new Stop('failed', `kc-reviewer ${name} did not return a report`)
  }
  let reports = await settle(reviewers.map(reviewer => () => runReviewer(reviewer)))

  // The reports are saved beside the gathered diff and check-review-round.sh is run on them through ops.
  const check = async pass => {
    const writes = reports.map((r, index) => `cat > ${prep.out_dir}/verdicts/${r.name}.txt <<'KC_REPORT_${index}'\n${r.text}\nKC_REPORT_${index}`).join('\n')
    const out = await ops(`verify${pass}`, `mkdir -p ${prep.out_dir}/verdicts\n${writes}\nbash ${CR()}/scripts/check-review-round.sh ${prep.out_dir} ${worktree}`, worktree)
    if (out.exit_code === 0) return []
    if (out.exit_code !== 1) throw new Stop('failed', `check-review-round.sh failed: ${out.output}`)
    return out.output.split('\n').map(l => l.trim()).filter(l => /^[\w-]+: /.test(l))
  }

  // A refused report goes back to its reviewer once; what is left is recorded and does not block the unit.
  let problems = await check('')
  if (problems.length) {
    const listed = problems.map(line => `- ${line}`).join('\n')
    const named = reviewers.filter(([name]) => problems.some(line => line.startsWith(`${name}: `)))
    const rerun = await settle(named.map(reviewer => () => runReviewer(reviewer, `\n\ncheck-review-round.sh refused your last report:\n${listed}\nReturn a complete report that fixes them.`, ' recheck')))
    reports = reports.map(r => rerun.find(again => again.name === r.name) || r)
    problems = await check(' recheck')
  }

  // A line cited twice by the bug reviewers is one finding that keeps both texts: they may be two problems.
  const byLocation = new Map()
  const rulesFails = []
  const rank = severity => Object.values(SEVERITY).reverse().indexOf(severity)
  const textOf = line => line.replace(/^.*?:L?\d+\S*( \([\w-]+\))?:?\s*/, '')
  for (const r of reports) {
    for (const line of r.findings) {
      const fail = toFail(line, r.name)
      const known = byLocation.get(fail.location)
      if (r.name === 'rules') rulesFails.push(fail)
      else if (!known) byLocation.set(fail.location, fail)
      else if (textOf(known.scenario) !== textOf(line)) {
        known.scenario += ` Also: ${textOf(line)}`
        if (rank(fail.severity) > rank(known.severity)) known.severity = fail.severity
      }
    }
  }
  const scopeFails = (prep.scope_fails || []).map(b => ({ location: 'scope', scenario: `scope ${b}`, severity: 'major', lens: 'scope' }))
  const fails = [...byLocation.values(), ...rulesFails, ...scopeFails]
  return { passed: !fails.length, fails, reviewProblems: problems.map(line => `verification: ${line}`) }
}

// ---------- QA: boot, personas in parallel, verifier, stop ----------
async function qaStage({ unit, tag, worktree, state, context, call, ops, note }) {
  const personas = unit.contract.personas
  try {
    const boot = await ops('boot app', `bash ${SCRIPTS}/boot-app.sh ${CONFIG_PATH} ${worktree} ${unit.index} ${state}`, worktree)
    if (boot.exit_code !== 0) throw new Stop('failed', `app did not boot: ${boot.output}`)
    const { url } = lastLineJson('boot app', boot.output)
    const login = CFG.launch.login ? `Login: ${JSON.stringify(CFG.launch.login)} (credentials are in those env vars)` : 'No login needed.'
    const reports = await settle(personas.map((persona, n) => () => call(
      `Persona: ${JSON.stringify(persona)}\nApp: ${url}\n${login}\nEvidence directory: ${state}/qa/${n}\n${context}`,
      { agentType: 'kc-autopilot:qa-persona', model: WORKERS, schema: QA, label: `${tag} qa ${persona.name}`, phase: 'QA' })))
    // A persona that saved nothing it ran did not really run; it counts as no report.
    reports.forEach((r, n) => {
      if (!r) note(`qa ${personas[n].name}`, 'null', 'persona returned nothing')
      else if (!(r.ran || []).length) { note(`qa ${personas[n].name}`, 'no evidence', 'persona saved nothing it ran; not counted'); reports[n] = null }
    })
    const reported = reports.filter(Boolean).length
    if (reported < LIMITS.qa_personas.min) throw new Stop('failed', `only ${reported} personas reported`)
    const qa = reports.map((r, n) => ({ persona: personas[n].name, bugs: r ? r.bugs : [], not_covered: r ? (r.not_covered || []) : ['agent returned nothing'] }))
    const verdict = await call(`App: ${url}\n${login}\nEvidence directory: ${state}/verify\n${context}\nContract with checks: ${JSON.stringify(unit.contract.criteria)}\nQA reports: ${JSON.stringify(qa)}`,
      { agentType: 'kc-autopilot:verifier', model: WORKERS, schema: VERDICT, label: `${tag} verifier`, phase: 'QA' })
    if (!verdict) {
      note('verifier', 'null', 'returned nothing')
      throw new Stop('failed', 'verifier returned nothing')
    }
    return verdict
  } finally {
    try {
      const stopped = await ops('stop app', `bash ${SCRIPTS}/stop-app.sh ${state} ${unit.index}`, worktree, { cleanup: true })
      if (stopped.exit_code !== 0) note('stop app', `exit ${stopped.exit_code}`, stopped.output)
    } catch (error) { note('stop app', 'failed', error.message) }
  }
}

function unitResult(unit, rounds, criteria, design, final, review, { qa, preexisting, problems }, decisions) {
  return {
    plan_title: A.plan.title, unit: { id: unit.id, title: unit.title }, rounds,
    criteria: criteria.map(({ id, statement, passes, evidence }) => ({ id, statement, passes, evidence })),
    staff: { design, final }, review, review_problems: problems, qa, qa_preexisting: preexisting, decisions,
  }
}

// ---------- run: dependency waves ----------
const UNITS = Object.fromEntries(A.units.map(u => [u.id, u]))
const ancestors = id => {
  const seen = new Set()
  const visit = d => { if (seen.has(d)) return; seen.add(d); (UNITS[d] ? UNITS[d].depends_on : []).forEach(visit) }
  ;(UNITS[id] ? UNITS[id].depends_on : []).forEach(visit)
  return seen
}
// Stacks are linear: a unit stacks on the dependency that transitively depends
// on all its other dependencies; with none, the plan is in conflict.
function stackParent(u) {
  if (!u.depends_on.length) return { parent: null }
  const covering = u.depends_on.find(d => u.depends_on.every(o => o === d || ancestors(d).has(o)))
  if (covering) return { parent: covering }
  for (const [i, a] of u.depends_on.entries()) {
    for (const b of u.depends_on.slice(i + 1)) {
      if (!ancestors(a).has(b) && !ancestors(b).has(a)) return { conflict: `depends on independent units ${a} and ${b}; make one depend on the other` }
    }
  }
  return { conflict: `no dependency of ${u.id} covers the others` }
}

const results = {}
const pendingUnits = [...A.units]
const notStarted = (u, status, reason) => ({ id: u.id, status, reason, rounds: 0, agents: 0, pr_url: null })
while (pendingUnits.length) {
  const ready = pendingUnits.filter(u => u.depends_on.every(d => results[d]))
  if (!ready.length) break
  for (const u of ready) pendingUnits.splice(pendingUnits.indexOf(u), 1)
  const runnable = []
  for (const u of ready) {
    const stack = stackParent(u)
    const blockedDep = u.depends_on.find(d => results[d].status !== 'done')
    if (stack.conflict) results[u.id] = notStarted(u, 'blocked:plan-conflict', stack.conflict)
    else if (blockedDep) results[u.id] = notStarted(u, 'skipped', `depends on ${blockedDep} (${results[blockedDep].status})`)
    else runnable.push({ unit: u, parent: stack.parent && results[stack.parent] })
  }
  for (let i = 0; i < runnable.length; i += LIMITS.max_parallel_units) {
    const wave = runnable.slice(i, i + LIMITS.max_parallel_units)
    const done = await parallel(wave.map(({ unit: u, parent }) => async () => {
      // A unit with no parent stacks on the base branch's own PR, when the run builds on one.
      try { return await deliverUnit(u, parent ? parent.branch : A.base_branch, parent ? parent.pr_url : A.base_pr) }
      catch (error) {
        const status = error instanceof Stop ? error.status : 'failed'
        log(`${u.id} ${status}: ${error.message}`)
        return { id: u.id, status, reason: error.message, pr_url: null, ...(error.progress || { rounds: 0, agents: 0, decisions: [] }) }
      }
    }))
    done.forEach((r, n) => { results[wave[n].unit.id] = r || notStarted(wave[n].unit, 'failed', 'unit returned nothing') })
  }
}
return { units: A.units.map(u => results[u.id] || notStarted(u, 'skipped', 'dependency never ran')) }
