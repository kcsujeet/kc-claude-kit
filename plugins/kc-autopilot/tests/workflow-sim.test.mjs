// Runs workflows/deliver.js against scripted agents to exercise its control
// flow (design check, fix rounds, QA, budget, dependency stacking) without
// spawning anything. Stubs mirror the runtime API documented at
// https://code.claude.com/docs/en/workflows: parallel() resolves a throwing
// thunk to null; agent() resolves to the schema object.
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { dirname, join } from 'node:path'
import { fileURLToPath } from 'node:url'

const here = dirname(fileURLToPath(import.meta.url))
const source = readFileSync(join(here, '..', 'workflows', 'deliver.js'), 'utf8')
const body = source.replace(/^export const meta = \{[\s\S]*?^\}\n/m, '')
const AsyncFunction = (async () => {}).constructor
const deliver = new AsyncFunction('agent', 'parallel', 'pipeline', 'phase', 'log', 'args', body)

const unitOf = label => label.split(' ')[0]

const SCOPE_PASS = 'SCOPE:\n- [N/A] §G1: local diff\n- [PASS] §G2: diff matches the unit scope\n- [N/A] §G3: no linked issue\n- [PASS] §G4: diff read whole'
// A kc-reviewer:code-review verdict block; boxes and findings are lines without the "- ".
function topicBlock(topic, status, boxes = [`[${status === 'FAIL' ? 'FAIL' : 'PASS'}] §X1: a.ts:3 checked`], findings = []) {
  return [`TOPIC: ${topic}`, `STATUS: ${status}`, 'BOXES:', ...boxes.map(b => `- ${b}`), 'FINDINGS:', ...findings.map(f => `- ${f}`)].join('\n')
}
const REVIEW_TOPICS = ['naming', 'clarity', 'structure', 'simplicity', 'datetime', 'react', 'rails', 'i18n', 'testing', 'correctness', 'project-conventions']

// Answers every agent with a clean, passing result; a scenario overrides by
// returning something other than undefined.
function defaultAnswer(prompt, { agentType, label }) {
  const unit = unitOf(label)
  if (agentType === 'kc-autopilot:ops') {
    if (label.endsWith('worktree')) return { exit_code: 0, output: JSON.stringify({ path: `/wt/${unit}`, branch: `ABC-1-unit-${unit}` }) }
    if (label.endsWith('boot app')) return { exit_code: 0, output: JSON.stringify({ url: 'http://localhost:4100/', port: 4100, log: '/l' }) }
    return { exit_code: 0, output: 'checks: 1/1 passed' }
  }
  if (agentType === 'kc-autopilot:engineer') {
    return label.endsWith('propose')
      ? { status: 'proposal', approaches: [{ summary: 'reuse', files: [], tradeoffs: 'small' }], recommendation: '0', summary: 'proposed' }
      : { status: 'done', summary: 'built', commits: ['abc123'] }
  }
  if (agentType === 'kc-autopilot:staff-reviewer') {
    return label.includes('design check')
      ? { verdict: 'pick', approach_index: 0, rationale: 'fits', direction: 'reuse it' }
      : { verdict: 'approve', rationale: 'proportionate' }
  }
  if (agentType === 'kc-autopilot:lens-reviewer') return { findings: [], skipped: '' }
  if (agentType === 'kc-autopilot:triage') return { fix: [], dismiss: [] }
  if (agentType === 'kc-autopilot:qa-persona') return { bugs: [], covered: ['AC1'], not_covered: [], ran: ['qa/0/probe.sh'] }
  if (agentType === 'kc-autopilot:verifier') return { criteria: [{ id: 'AC1', passes: true, evidence: 'test ok' }], confirmed: [], dropped: [] }
  if (agentType === 'kc-autopilot:shipper') return { pr_url: `https://github.com/o/r/pull/${unit}`, body: `/s/${unit}/pr-body.md`, stack: 'none', ci: 'pass', failures: '', notes: '' }
  if (agentType === 'kc-reviewer:reviewer') return topicBlock(prompt.match(/^Topics: (\S+)/m)[1], 'PASS')
  if (agentType === 'kc-autopilot:review-prep') return { exit_code: 0, output: 'HEAD_SHA=abc', head_sha: 'abc', diff_file: '/s/review.diff', changed_files: '/s/changed-files.txt', files: ['counter.js', 'a.ts'], scope: SCOPE_PASS }
  if (agentType === 'kc-autopilot:skeptic') return { verdicts: [] }
  throw new Error(`no scripted answer for ${label}`)
}

const criterion = id => ({ id, statement: `${id} holds.`, check: { kind: 'test', how: 'bun test' } })
const persona = name => ({ name, goals: 'g', behaviour: 'b' })

function unit(id, index, dependsOn = [], contract = {}) {
  return {
    id, index, title: `Unit ${id}`, scope: 'scope', depends_on: dependsOn,
    contract: { criteria: [criterion('AC1')], personas: [persona('newbie')], branch: `ABC-1-unit-${id}`, pr_title: `ABC-1 Unit ${id}`, ...contract },
  }
}

const labelled = (calls, label) => calls.filter(c => c.label === label)
const passing = ids => ({ criteria: ids.map(id => ({ id, passes: true, evidence: 'ok' })), confirmed: [], dropped: [] })
// Answers the first `times` calls matching `match` with `value` (a function is
// called, so it can throw), then falls back to the defaults.
function firstCalls(match, value, times = 1) {
  let seen = 0
  return (prompt, opts) => (match(opts, prompt) && seen++ < times ? (typeof value === 'function' ? value() : value) : undefined)
}
const isType = type => opts => opts.agentType === `kc-autopilot:${type}`
const hasLabel = text => opts => opts.label.includes(text)
const isTopic = topic => (opts, prompt) => opts.agentType === 'kc-reviewer:reviewer' && prompt.startsWith(`Topics: ${topic}\n`)

async function simulate({ units = [unit('U1', 0)], limits = {}, answer = () => undefined, dryRun = false, base = {}, config = {} } = {}) {
  const calls = []
  const args = {
    run_id: 'r1', repo: '/repo', code_review_root: '/cr', run_dir: '/repo/.autopilot/runs/r1', plugin_root: '/plugin', dry_run: dryRun, base_branch: 'main', ...base,
    plan: { title: 'Plan', goal: 'goal', out_of_scope: 'none' }, architecture: 'arch',
    config: {
      launch: { login: null }, review: { extra_agents: [], skills: [] },
      limits: { max_fix_rounds: 2, max_parallel_units: 2, max_agents_per_unit: 120, qa_personas: { min: 1, max: 5 }, ...limits },
      models: { workers: 'sonnet', staff: 'best' },
      ...config,
    },
    units,
  }
  const agent = async (prompt, opts) => {
    calls.push({ prompt, ...opts })
    const scripted = answer(prompt, opts, calls)
    return scripted === undefined ? defaultAnswer(prompt, opts) : scripted
  }
  const parallel = thunks => Promise.all(thunks.map(t => Promise.resolve().then(t).catch(() => null)))
  const out = await deliver(agent, parallel, async () => [], () => {}, () => {}, args)
  return { byId: Object.fromEntries(out.units.map(u => [u.id, u])), calls }
}

const tests = {
  'happy path ships with zero rounds': async () => {
    const { byId } = await simulate()
    assert.equal(byId.U1.status, 'done', byId.U1.reason)
    assert.equal(byId.U1.pr_url, 'https://github.com/o/r/pull/U1')
    assert.equal(byId.U1.rounds, 0)
    assert.equal(byId.U1.result.rounds, 0)
  },

  'a confirmed QA bug costs one round and lands in result.qa': async () => {
    let verifierCalls = 0
    const { byId } = await simulate({
      answer: (p, { agentType }) => {
        if (agentType !== 'kc-autopilot:verifier' || verifierCalls++ > 0) return undefined
        return { criteria: [{ id: 'AC1', passes: true, evidence: 'ok' }], confirmed: [{ title: 'double click inserts twice', steps: ['open', 'double click'], evidence: '/e/1.png', persona: 'newbie' }], dropped: [] }
      },
    })
    assert.equal(byId.U1.status, 'done')
    assert.equal(byId.U1.rounds, 1)
    const newbie = byId.U1.result.qa.find(q => q.persona === 'newbie')
    assert.deepEqual(newbie.confirmed, ['double click inserts twice'])
    assert.deepEqual(newbie.evidence, ['/e/1.png'])
  },

  'a pre-existing QA bug costs no round and lands in result.qa_preexisting': async () => {
    const bug = { title: 'corrupt count shows NaN', steps: ['set count=abc', 'reload'], evidence: '/e/nan.png', persona: 'newbie', origin: 'pre-existing' }
    const { byId, calls } = await simulate({
      answer: (p, { agentType }) => (agentType === 'kc-autopilot:verifier' ? { criteria: [{ id: 'AC1', passes: true, evidence: 'ok' }], confirmed: [bug, bug], dropped: [] } : undefined),
    })
    assert.equal(byId.U1.status, 'done')
    assert.equal(byId.U1.rounds, 0)
    assert.equal(labelled(calls, 'U1 engineer fix').length, 0)
    assert.deepEqual(byId.U1.result.qa_preexisting, [{ title: bug.title, steps: bug.steps, evidence: bug.evidence }])
    assert.deepEqual(byId.U1.result.qa.find(q => q.persona === 'newbie').confirmed, [])
  },

  'a caused QA bug is fixed while a pre-existing one in the same verdict is only reported': async () => {
    let verifierCalls = 0
    const { byId, calls } = await simulate({
      answer: (p, { agentType }) => {
        if (agentType !== 'kc-autopilot:verifier' || verifierCalls++ > 0) return undefined
        return { criteria: [{ id: 'AC1', passes: true, evidence: 'ok' }], dropped: [], confirmed: [
          { title: 'reset leaves stale view', steps: ['add', 'reset'], evidence: '/e/1.png', persona: 'newbie', origin: 'caused' },
          { title: 'NaN on corrupt count', steps: ['set abc'], evidence: '/e/2.png', persona: 'newbie', origin: 'pre-existing' }] }
      },
    })
    assert.equal(byId.U1.rounds, 1)
    const fix = labelled(calls, 'U1 engineer fix')[0].prompt
    assert.ok(fix.includes('reset leaves stale view') && !fix.includes('NaN on corrupt count'))
    assert.deepEqual(byId.U1.result.qa_preexisting.map(b => b.title), ['NaN on corrupt count'])
  },

  'checks that never pass stop the unit as blocked:no-converge': async () => {
    const { byId, calls } = await simulate({
      answer: (p, { label }) => (label.endsWith(' checks') ? { exit_code: 1, output: 'FAIL bun test' } : undefined),
    })
    assert.equal(byId.U1.status, 'blocked:no-converge')
    assert.equal(byId.U1.rounds, 3, 'max_fix_rounds 2: the third failure stops the unit')
    assert.equal(calls.filter(c => c.label === 'U1 engineer fix').length, 2)
    assert.ok(byId.U1.decisions.some(d => d.step === 'design check'))
    assert.equal(byId.U1.decisions.filter(d => d.step.startsWith('round')).length, 3)
  },

  'plan-conflict blocks the unit and skips its dependent': async () => {
    const { byId, calls } = await simulate({
      units: [unit('U1', 0), unit('U2', 1, ['U1'])],
      answer: (p, { label }) => (label === 'U1 engineer propose' ? { status: 'plan-conflict', summary: 's', notes: 'plan says X, code says Y' } : undefined),
    })
    assert.equal(byId.U1.status, 'blocked:plan-conflict')
    assert.equal(byId.U1.reason, 'plan says X, code says Y')
    assert.equal(byId.U2.status, 'skipped')
    assert.ok(!calls.some(c => c.label.startsWith('U2')))
  },

  'two rejected proposals block the unit as blocked:no-approach': async () => {
    const { byId, calls } = await simulate({
      answer: (p, { label }) => (label.includes('design check') ? { verdict: 'rework', rationale: 'too big', direction: 'change less' } : undefined),
    })
    assert.equal(byId.U1.status, 'blocked:no-approach')
    assert.equal(calls.filter(c => c.label === 'U1 engineer propose').length, 2)
    assert.equal(byId.U1.decisions.filter(d => d.outcome === 'rework').length, 2)
  },

  'the per-unit agent budget blocks the unit as blocked:budget': async () => {
    const { byId, calls } = await simulate({ limits: { max_agents_per_unit: 10 } })
    assert.equal(byId.U1.status, 'blocked:budget')
    assert.equal(byId.U1.agents, 10)
    assert.equal(calls.length, 10, 'no agent call past the budget')
  },

  'a dependent unit stacks on its parent branch and PR': async () => {
    const { byId, calls } = await simulate({ units: [unit('U1', 0), unit('U2', 1, ['U1'])] })
    assert.equal(byId.U1.status, 'done')
    assert.equal(byId.U2.status, 'done')
    const worktree = calls.find(c => c.label === 'U2 worktree')
    assert.match(worktree.prompt, /worktree\.sh create \/repo r1 U2 ABC-1-unit-U1 ABC-1-unit-U2$/m)
    const ship = calls.find(c => c.label === 'U2 ship')
    assert.match(ship.prompt, /^parent_pr: https:\/\/github\.com\/o\/r\/pull\/U1$/m)
    assert.match(ship.prompt, /^Base: ABC-1-unit-U1$/m)
    assert.match(calls.find(c => c.label === 'U1 ship').prompt, /^parent_pr: none$/m)
  },

  'a unit with no parent stacks on the base branch PR': async () => {
    const { calls } = await simulate({
      units: [unit('U1', 0), unit('U2', 1, ['U1'])],
      base: { base_branch: 'feature', base_pr: 'https://github.com/o/r/pull/7' },
    })
    const ship = calls.find(c => c.label === 'U1 ship')
    assert.match(ship.prompt, /^parent_pr: https:\/\/github\.com\/o\/r\/pull\/7$/m)
    assert.match(ship.prompt, /^Base: feature$/m)
    assert.match(calls.find(c => c.label === 'U2 ship').prompt, /^parent_pr: https:\/\/github\.com\/o\/r\/pull\/U1$/m)
  },

  'CI that keeps failing blocks the unit but keeps its PR url': async () => {
    const { byId } = await simulate({
      answer: (p, { agentType, label }) => (agentType === 'kc-autopilot:shipper' ? { pr_url: `https://github.com/o/r/pull/${unitOf(label)}`, body: '/b', stack: 'none', ci: 'fail', failures: 'lint' } : undefined),
    })
    assert.equal(byId.U1.status, 'blocked:no-converge')
    assert.equal(byId.U1.pr_url, 'https://github.com/o/r/pull/U1')
  },

  'a shipper that rendered no PR body fails the unit, even in a dry run': async () => {
    const { byId } = await simulate({
      dryRun: true,
      answer: firstCalls(isType('shipper'), { pr_url: null, body: '', stack: 'none', ci: 'skipped', notes: 'hook denied the write' }),
    })
    assert.equal(byId.U1.status, 'failed')
    assert.equal(byId.U1.reason, 'shipper rendered no PR body: hook denied the write')
  },

  'a shipper that opens no PR outside a dry run fails the unit': async () => {
    const { byId } = await simulate({
      answer: (p, { agentType }) => (agentType === 'kc-autopilot:shipper' ? { pr_url: null, body: '/b', stack: 'none', ci: 'none', notes: 'push rejected' } : undefined),
    })
    assert.equal(byId.U1.status, 'failed')
    assert.match(byId.U1.reason, /push rejected/)
  },

  'the ship prompt carries only the deferred minor items, never the run result': async () => {
    const { calls } = await simulate({
      answer: (p, { label }) => (label === 'U1 lens security r1' ? { findings: [{ location: 'a.js:1', scenario: 'tiny', severity: 'minor' }] } : undefined),
    })
    const prompt = labelled(calls, 'U1 ship')[0].prompt
    assert.match(prompt, /^Deferred minor items: \[.*\]$/m)
    assert.doesNotMatch(prompt, /Unit result|"criteria"|"decisions"/)
  },

  'ops, shipper, persona and verifier prompts name the scripts directory': async () => {
    const { calls } = await simulate()
    for (const type of ['ops', 'shipper', 'qa-persona', 'verifier']) {
      for (const c of calls.filter(x => x.agentType === `kc-autopilot:${type}`)) assert.match(c.prompt, /^Scripts directory: \/plugin\/scripts$/m, c.label)
    }
    for (const type of ['qa-persona', 'verifier']) assert.match(calls.find(c => c.agentType === `kc-autopilot:${type}`).prompt, /^Evidence directory: \//m)
  },

  // ---- verifier evidence against the contract ----
  'a failing criterion goes back to the engineer with its evidence': async () => {
    const { byId, calls } = await simulate({
      answer: firstCalls(isType('verifier'), { criteria: [{ id: 'AC1', passes: false, evidence: 'got 500' }], confirmed: [], dropped: [] }),
    })
    assert.equal(byId.U1.status, 'done')
    assert.equal(byId.U1.rounds, 1)
    assert.match(labelled(calls, 'U1 engineer fix')[0].prompt, /^- AC1 fails: got 500$/m)
  },

  'a criterion the verifier leaves out fails as not checked': async () => {
    const { byId, calls } = await simulate({
      units: [unit('U1', 0, [], { criteria: [criterion('AC1'), criterion('AC2')] })],
      answer: (p, opts) => (isType('verifier')(opts) ? passing(['AC1']) : undefined),
    })
    assert.equal(byId.U1.status, 'blocked:no-converge')
    assert.match(byId.U1.reason, /AC2 not checked by verifier/)
    assert.match(labelled(calls, 'U1 engineer fix')[0].prompt, /^- AC2 not checked by verifier$/m)
  },

  'only passes === true counts as passing': async () => {
    const { byId } = await simulate({
      answer: firstCalls(isType('verifier'), { criteria: [{ id: 'AC1', passes: 'yes', evidence: 'looked fine' }], confirmed: [], dropped: [] }),
    })
    assert.equal(byId.U1.rounds, 1)
  },

  'the PR result lists exactly the contract criteria': async () => {
    const { byId } = await simulate({
      units: [unit('U1', 0, [], { criteria: [criterion('AC1'), criterion('AC2')] })],
      answer: (p, opts) => (isType('verifier')(opts) ? passing(['AC9', 'AC2', 'AC1']) : undefined),
    })
    assert.equal(byId.U1.status, 'done')
    assert.deepEqual(byId.U1.result.criteria.map(c => [c.id, c.statement, c.passes]), [['AC1', 'AC1 holds.', true], ['AC2', 'AC2 holds.', true]])
  },

  'a verifier that returns nothing fails the unit and still stops the app': async () => {
    const { byId, calls } = await simulate({ answer: firstCalls(isType('verifier'), null) })
    assert.equal(byId.U1.status, 'failed')
    assert.equal(labelled(calls, 'U1 stop app').length, 1)
    assert.ok(byId.U1.decisions.some(d => d.step === 'verifier' && d.outcome === 'null'))
  },

  'a verifier that throws fails the unit and still stops the app': async () => {
    const { byId, calls } = await simulate({ answer: firstCalls(isType('verifier'), () => { throw new Error('agent crashed') }) })
    assert.equal(byId.U1.status, 'failed')
    assert.equal(labelled(calls, 'U1 stop app').length, 1)
  },

  // ---- kc-reviewer topics ----
  'review dispatches one kc-reviewer:reviewer per topic, then runs the verification script on their blocks': async () => {
    const { byId, calls } = await simulate()
    assert.equal(byId.U1.status, 'done')
    const prep = labelled(calls, 'U1 review prep')[0]
    assert.match(prep.prompt, /cd \/wt\/U1 && bash \/cr\/scripts\/gather-review\.sh --branch main --out-dir \/repo\/\.autopilot\/runs\/r1\/U1\/review\/r1$/m)
    const reviewerCalls = calls.filter(c => c.agentType && c.agentType.startsWith('kc-reviewer:'))
    assert.ok(reviewerCalls.every(c => c.agentType === 'kc-reviewer:reviewer'), 'one agent type, and no verification agent')
    // react and rails have no .jsx/.tsx or Ruby file in the diff, so they get their N/A block without an agent.
    const graded = REVIEW_TOPICS.filter(t => t !== 'react' && t !== 'rails')
    assert.deepEqual(reviewerCalls.map(c => c.prompt.match(/^Topics: (\S+)/m)[1]), graded)
    for (const c of reviewerCalls) {
      for (const input of ['Head SHA: abc', 'Diff file: /s/review.diff', 'Changed files: /s/changed-files.txt', 'Repo root: /wt/U1']) assert.ok(c.prompt.includes(input), `${c.label} lacks ${input}`)
    }
    const verify = labelled(calls, 'U1 verify')[0]
    assert.equal(verify.agentType, 'kc-autopilot:ops')
    assert.ok(calls.indexOf(verify) > Math.max(...reviewerCalls.map(c => calls.indexOf(c))), 'verification runs after every topic returned')
    assert.match(verify.prompt, new RegExp(`bash /cr/scripts/verify-topic-blocks\\.sh --topics ${graded.join(',')} /repo/\\.autopilot/runs/r1/U1/review/r1 /wt/U1$`, 'm'))
    for (const t of graded) assert.ok(verify.prompt.includes(`cat > /repo/.autopilot/runs/r1/U1/review/r1/verdicts/${t}.txt <<'KC_BLOCK_`) && verify.prompt.includes(`TOPIC: ${t}\nSTATUS: PASS`), `the verification run lacks ${t}'s block`)
    assert.ok(verify.prompt.includes(SCOPE_PASS))
    assert.equal(labelled(calls, 'U1 verify recheck').length, 0)
  },

  'a FAIL box becomes a topic finding for triage': async () => {
    let failed = false
    const { byId, calls } = await simulate({
      answer: (p, o) => {
        if (!isTopic('naming')(o, p) || failed) return undefined
        failed = true
        return topicBlock('naming', 'FAIL', ['[FAIL] §N2: counter.js:4 `x` is opaque'], ['🟠 counter.js:4: `x` is opaque. Rename `nextCount`'])
      },
    })
    assert.equal(byId.U1.status, 'done')
    const triage = labelled(calls, 'U1 triage')[0].prompt
    const fails = JSON.parse(triage.match(/^Topic FAILs: (.*)$/m)[1])
    assert.deepEqual(fails, [{ location: 'counter.js:4', scenario: 'naming: 🟠 counter.js:4: `x` is opaque. Rename `nextCount`', severity: 'major', lens: 'naming' }])
  },

  'a verification problem about one topic re-runs only that topic, then the script once more': async () => {
    const { byId, calls } = await simulate({
      answer: firstCalls(hasLabel('verify'), { exit_code: 1, output: 'verdicts/naming.txt: §N1 has no evidence: say what was checked and what was found' }),
    })
    assert.equal(byId.U1.status, 'done')
    assert.equal(byId.U1.rounds, 0, 'receipt-only items never cost an engineer round')
    assert.equal(labelled(calls, 'U1 triage').length, 0)
    const rechecks = calls.filter(c => c.label.endsWith(' recheck'))
    assert.deepEqual(rechecks.map(c => c.label), ['U1 topic naming recheck', 'U1 verify recheck'])
    assert.match(rechecks[0].prompt, /failed your last block's receipts:\n- verdicts\/naming\.txt: §N1 has no evidence/)
    assert.deepEqual(byId.U1.result.review_receipts_incomplete, [])
  },

  'problems left after the recheck are recorded and do not block the unit': async () => {
    const stillFailing = { exit_code: 1, output: 'verdicts/testing.txt: §T6 gives a count, not per-hit verdicts' }
    const { byId, calls } = await simulate({ answer: firstCalls(hasLabel('verify'), stillFailing, 2) })
    assert.equal(byId.U1.status, 'done')
    assert.equal(byId.U1.rounds, 0)
    assert.equal(labelled(calls, 'U1 topic testing recheck').length, 1)
    assert.deepEqual(byId.U1.result.review_receipts_incomplete, ['verification: verdicts/testing.txt: §T6 gives a count, not per-hit verdicts'])
  },

  'a problem that names no topic has nothing to re-run and is recorded': async () => {
    const aboutScope = { exit_code: 1, output: 'verdicts/: no SCOPE: block marking §G1 to §G5 once each' }
    const { byId, calls } = await simulate({ answer: firstCalls(hasLabel('verify'), aboutScope, 2) })
    assert.equal(byId.U1.status, 'done')
    assert.equal(byId.U1.rounds, 0, 'review write-up items never cost an engineer round')
    assert.equal(labelled(calls, 'U1 triage').length, 0)
    assert.equal(calls.filter(c => c.label.endsWith(' recheck') && c.agentType === 'kc-reviewer:reviewer').length, 0)
    assert.deepEqual(byId.U1.result.review_receipts_incomplete, ['verification: verdicts/: no SCOPE: block marking §G1 to §G5 once each'])
  },

  'a verification script that cannot run fails the unit': async () => {
    const { byId } = await simulate({ answer: firstCalls(hasLabel('verify'), { exit_code: 2, output: 'verify-topic-blocks.sh: no review.diff' }) })
    assert.equal(byId.U1.status, 'failed')
    assert.match(byId.U1.reason, /verify-topic-blocks\.sh failed: verify-topic-blocks\.sh: no review\.diff/)
  },

  'a topic that returns nothing once is retried': async () => {
    const { byId, calls } = await simulate({ answer: firstCalls(isTopic('clarity'), null) })
    assert.equal(byId.U1.status, 'done')
    assert.equal(labelled(calls, 'U1 topic clarity retry').length, 1)
    assert.ok(byId.U1.decisions.some(d => d.step === 'topic clarity' && d.outcome === 'null'))
  },

  'a topic that returns nothing twice fails the unit closed': async () => {
    const { byId, calls } = await simulate({ answer: firstCalls(isTopic('clarity'), null, 2) })
    assert.equal(byId.U1.status, 'failed')
    assert.equal(byId.U1.reason, 'kc-reviewer clarity topic did not return a block')
    assert.equal(labelled(calls, 'U1 triage').length, 0)
  },

  'a topic block without STATUS or BOXES is rejected like a null': async () => {
    const { byId } = await simulate({ answer: firstCalls(isTopic('naming'), 'naming looks fine', 2) })
    assert.equal(byId.U1.status, 'failed')
  },

  'a PASS that lists a finding fails the review': async () => {
    let done = false
    const { calls } = await simulate({
      answer: (p, o) => {
        if (!isTopic('testing')(o, p) || done) return undefined
        done = true
        return topicBlock('testing', 'PASS', ['[PASS] §T1: ok'], ['🟠 a.test.js:9: loose toBeTruthy. Use toBe(1)'])
      },
    })
    const fails = JSON.parse(labelled(calls, 'U1 triage')[0].prompt.match(/^Topic FAILs: (.*)$/m)[1])
    assert.deepEqual(fails.map(f => [f.location, f.severity]), [['a.test.js:9', 'major']])
  },

  'a FAIL in the SCOPE block fails the review': async () => {
    const { byId, calls } = await simulate({
      answer: firstCalls(hasLabel('review prep'), { exit_code: 0, output: '', head_sha: 'abc', diff_file: '/d', changed_files: '/c', scope: 'SCOPE:\n- [FAIL] §G2: adds an unrelated refactor of load()' }),
    })
    assert.equal(byId.U1.status, 'done')
    assert.ok(labelled(calls, 'U1 triage')[0].prompt.includes('§G2: adds an unrelated refactor of load()'))
  },

  'a failed gather fails the unit': async () => {
    const { byId } = await simulate({ answer: firstCalls(hasLabel('review prep'), { exit_code: 2, output: 'base not found', head_sha: '', diff_file: '', changed_files: '', scope: '' }) })
    assert.equal(byId.U1.status, 'failed')
    assert.match(byId.U1.reason, /kc-reviewer gather failed: base not found/)
  },

  'a FAILED topic without FAIL boxes or findings is retried once like a malformed block': async () => {
    const { byId, calls } = await simulate({ answer: firstCalls(isTopic('naming'), topicBlock('naming', 'FAIL', ['PASS §N1: ok, not in [FAIL] form'])) })
    assert.equal(byId.U1.status, 'done')
    assert.equal(labelled(calls, 'U1 topic naming retry').length, 1)
    assert.ok(byId.U1.decisions.some(d => d.step === 'topic naming' && d.outcome === 'malformed'))
    assert.equal(labelled(calls, 'U1 triage').length, 0, 'the retry passed, so nothing reaches triage')
  },

  'a FAILED topic without FAIL boxes or findings twice still reaches triage': async () => {
    const { byId, calls } = await simulate({ answer: firstCalls(isTopic('naming'), topicBlock('naming', 'FAIL', ['PASS §N1: ok, not in [FAIL] form']), 2) })
    assert.equal(byId.U1.status, 'done')
    const fails = JSON.parse(labelled(calls, 'U1 triage')[0].prompt.match(/^Topic FAILs: (.*)$/m)[1])
    assert.deepEqual(fails.map(f => f.scenario), ['naming: FAILED without box details'])
  },

  'triage sees what the plan and dependent units specify, and dismisses a rename of it': async () => {
    let failed = false
    const units = [unit('U1', 0, [], { criteria: [{ id: 'AC1', statement: 'reset(storage) returns 0.', check: { kind: 'test', how: 't' } }] }),
      unit('U2', 1, ['U1'], { criteria: [{ id: 'AC2', statement: 'The Reset button calls reset.', check: { kind: 'ui', how: 'u' } }] })]
    units[0].scope = 'A `reset(storage)` function in counter.js with a test.'
    units[1].scope = 'The button wired to reset.'
    const { byId, calls } = await simulate({
      units,
      answer: (p, o) => {
        const { agentType } = o
        if (agentType === 'kc-autopilot:verifier') return passing(['AC1', 'AC2'])
        if (isTopic('naming')(o, p) && !failed) {
          failed = true
          return topicBlock('naming', 'FAIL', ['[FAIL] §N5: counter.js:3 bare verb'], ['🟠 counter.js:3: `reset` is a bare verb. Rename `resetCount`'])
        }
        if (agentType === 'kc-autopilot:triage') {
          assert.match(p, /^Plan specifies .*"specified by plan"/m)
          assert.match(p, /^This unit: .*reset\(storage\)/m)
          assert.match(p, /^Units that depend on this one: .*"id":"U2".*The Reset button calls reset\./m)
          return { fix: [], dismiss: [{ finding: 'counter.js:3 rename reset', reason: 'specified by plan: U1 scope names `reset(storage)` and U2 calls it' }] }
        }
        return undefined
      },
    })
    assert.equal(byId.U1.status, 'done')
    assert.equal(byId.U1.rounds, 0)
    assert.match(byId.U1.result.review.dismissed[0].reason, /^specified by plan/)
    assert.equal(labelled(calls, 'U1 triage').length, 1)
  },

  'a review with only minor findings lists them in the PR and costs no round': async () => {
    const nit = topicBlock('clarity', 'FAIL', ['[FAIL] §C3: counter.js:3 comment restates code'], ['🟡 counter.js:3: the comment restates the code. Delete it'])
    const { byId, calls } = await simulate({
      limits: { max_fix_rounds: 4 },
      answer: (p, o) => {
        if (isTopic('clarity')(o, p)) return nit
        if (o.agentType === 'kc-autopilot:triage') return { fix: [{ finding: 'counter.js:3 comment restates code', reason: 'topic FAIL in this diff' }], dismiss: [] }
        return undefined
      },
    })
    assert.equal(byId.U1.status, 'done')
    assert.equal(byId.U1.rounds, 0, 'minor findings never start a round on their own')
    assert.equal(labelled(calls, 'U1 triage').length, 0)
    assert.deepEqual(byId.U1.result.review.deferred_minor, ['counter.js:3 clarity: 🟡 counter.js:3: the comment restates the code. Delete it'])
  },

  'a major topic finding still costs a fix round after two rounds': async () => {
    const bug = topicBlock('correctness', 'FAIL', ['[FAIL] §K1: counter.js:4 off by one'], ['🟠 counter.js:4: reset writes 1 instead of 0. Write 0'])
    const { byId } = await simulate({
      limits: { max_fix_rounds: 3 },
      answer: (p, o) => {
        if (isTopic('correctness')(o, p)) return bug
        if (o.agentType === 'kc-autopilot:triage') return { fix: [{ finding: 'counter.js:4 off by one', reason: 'real bug' }], dismiss: [] }
        return undefined
      },
    })
    assert.equal(byId.U1.status, 'blocked:no-converge')
  },

  // ---- decision history across rounds ----
  'a round-2 finding that reverses a round-1 fix is dismissed with the history in view': async () => {
    let triageCalls = 0
    let lensCalls = 0
    const { byId, calls } = await simulate({
      answer: (p, { agentType, label }) => {
        if (label === 'U1 lens plan-fit r1') {
          lensCalls += 1
          if (lensCalls > 2) return { findings: [] }
          return lensCalls === 1
            ? { findings: [{ location: 'counter.js:1', scenario: "'count' literal repeated three times", severity: 'major' }] }
            : { findings: [{ location: 'counter.js:1', scenario: 'COUNT_KEY constant is beyond the plan scope; inline it', severity: 'major' }] }
        }
        if (agentType !== 'kc-autopilot:triage') return undefined
        triageCalls += 1
        if (triageCalls === 1) return { fix: [{ finding: "counter.js:1 'count' literal repeated three times", reason: 'DRY: extract COUNT_KEY' }], dismiss: [] }
        const history = p.match(/^Earlier review decisions .*?: (\[.*\])$/m)
        assert.ok(history, 'round-2 triage gets the decision history')
        assert.deepEqual(JSON.parse(history[1]), [{ round: 1, decision: 'fixed', finding: "counter.js:1 'count' literal repeated three times", reason: 'DRY: extract COUNT_KEY' }])
        assert.match(p, /reverses round N decision without new scenario/)
        return { fix: [], dismiss: [{ finding: 'counter.js:1 COUNT_KEY constant is beyond the plan scope; inline it', reason: 'reverses round 1 decision without new scenario' }] }
      },
    })
    assert.equal(byId.U1.status, 'done')
    assert.equal(byId.U1.rounds, 1, 'the reversal costs no second round')
    assert.deepEqual(byId.U1.result.review.dismissed.map(d => d.reason), ['reverses round 1 decision without new scenario'])
    const [first, second] = labelled(calls, 'U1 lens plan-fit r1')
    assert.ok(!/Earlier review decisions/.test(first.prompt), 'round 1 has no history')
    assert.match(second.prompt, /Earlier review decisions .*'count' literal repeated three times/)
  },

  'a QA-driven fix enters the history later review rounds see': async () => {
    let verifierCalls = 0
    const { byId, calls } = await simulate({
      answer: (p, { agentType }) => {
        if (agentType !== 'kc-autopilot:verifier' || verifierCalls++ > 0) return undefined
        return { criteria: [{ id: 'AC1', passes: true, evidence: 'ok' }], dropped: [], confirmed: [
          { title: 'corrupt count shows NaN', steps: ['set count=abc', 'reload'], evidence: '/e/1.png', persona: 'newbie', origin: 'caused' }] }
      },
    })
    assert.equal(byId.U1.status, 'done')
    const secondLens = labelled(calls, 'U1 lens plan-fit r1')[1].prompt
    const history = JSON.parse(secondLens.match(/^Earlier review decisions .*?: (\[.*\])$/m)[1])
    assert.deepEqual(history, [{ round: 1, decision: 'fixed', finding: 'QA: corrupt count shows NaN', reason: 'confirmed by the verifier (newbie): set count=abc → reload' }])
  },

  // ---- lenses and personas ----
  'a lens that returns nothing once is retried': async () => {
    const { byId, calls } = await simulate({ answer: firstCalls(hasLabel('lens security r1'), null) })
    assert.equal(byId.U1.status, 'done')
    assert.equal(labelled(calls, 'U1 lens security r1 retry').length, 1)
  },

  'a lens that returns nothing twice fails the unit': async () => {
    const { byId } = await simulate({ answer: firstCalls(hasLabel('lens security r1'), null, 2) })
    assert.equal(byId.U1.status, 'failed')
    assert.equal(byId.U1.reason, 'lens security did not run')
  },

  'every agent call names an agent type, so the guard applies; prep and skeptics are autopilot agents on workers': async () => {
    const { calls } = await simulate({
      answer: firstCalls(hasLabel('lens data r1'), { findings: [{ location: 'b.ts:2', scenario: 's', consequence: 'c', severity: 'major' }] }),
    })
    assert.deepEqual(calls.filter(c => !c.agentType).map(c => c.label), [])
    const prep = labelled(calls, 'U1 review prep')
    assert.deepEqual(prep.map(c => [c.agentType, c.model]), [['kc-autopilot:review-prep', 'sonnet']])
    const skeptics = calls.filter(c => c.label.includes('skeptic'))
    assert.equal(skeptics.length, 2)
    assert.ok(skeptics.every(c => c.agentType === 'kc-autopilot:skeptic' && c.model === 'sonnet'))
  },

  'a lens skip is recorded in the decision log': async () => {
    const { byId } = await simulate({ answer: firstCalls(hasLabel('lens data'), { findings: [], skipped: 'no data changes' }) })
    assert.ok(byId.U1.decisions.some(d => d.step === 'lens data' && d.outcome === 'skipped' && d.reason === 'no data changes'))
  },

  'a persona that saved no evidence does not count as a report': async () => {
    const { byId } = await simulate({
      units: [unit('U1', 0, [], { personas: [persona('newbie'), persona('expert')] })],
      limits: { qa_personas: { min: 2, max: 5 } },
      answer: firstCalls(hasLabel('qa expert'), { bugs: [], covered: ['AC1'], not_covered: [], ran: [] }),
    })
    assert.equal(byId.U1.status, 'failed')
    assert.equal(byId.U1.reason, 'only 1 personas reported')
    assert.ok(byId.U1.decisions.some(d => d.step === 'qa expert' && d.outcome === 'no evidence'))
  },

  'fewer persona reports than qa_personas.min fail the unit': async () => {
    const { byId, calls } = await simulate({
      units: [unit('U1', 0, [], { personas: [persona('newbie'), persona('expert')] })],
      limits: { qa_personas: { min: 2, max: 5 } },
      answer: firstCalls(hasLabel('qa expert'), null),
    })
    assert.equal(byId.U1.status, 'failed')
    assert.equal(byId.U1.reason, 'only 1 personas reported')
    assert.ok(byId.U1.decisions.some(d => d.step === 'qa expert' && d.outcome === 'null'))
    assert.equal(labelled(calls, 'U1 stop app').length, 1)
  },

  'a contract with fewer personas than qa_personas.min fails before any agent runs': async () => {
    const { byId, calls } = await simulate({ limits: { qa_personas: { min: 3, max: 5 } } })
    assert.equal(byId.U1.status, 'failed')
    assert.equal(calls.length, 0)
  },

  'two skeptics judge every serious lens finding at once; minor ones skip them': async () => {
    const found = (severity, where) => ({ findings: [{ location: where, scenario: 's', consequence: 'c', severity, lens: 'data' }] })
    const minor = firstCalls(hasLabel('lens data r1'), found('minor', 'a.ts:1'))
    const major = firstCalls(hasLabel('lens security r1'), found('major', 'b.ts:2'))
    const { byId, calls } = await simulate({ answer: (p, o) => minor(p, o) ?? major(p, o) })
    assert.equal(byId.U1.status, 'done')
    const skeptics = calls.filter(c => c.agentType === 'kc-autopilot:skeptic')
    assert.deepEqual(skeptics.map(c => c.label), ['U1 skeptic 1', 'U1 skeptic 2'])
    assert.ok(skeptics.every(c => c.prompt.includes('b.ts:2') && !c.prompt.includes('a.ts:1')))
    const triage = labelled(calls, 'U1 triage')[0].prompt
    assert.ok(triage.includes('a.ts:1') && triage.includes('b.ts:2'))
  },

  'a finding refuted by both skeptics is dropped; one refutation keeps it': async () => {
    const found = { findings: [{ location: 'b.ts:2', scenario: 's', severity: 'major' }, { location: 'c.ts:3', scenario: 't', severity: 'major' }] }
    const lens = firstCalls(hasLabel('lens security r1'), found)
    const { calls } = await simulate({
      answer: (p, o) => lens(p, o) ?? (o.agentType === 'kc-autopilot:skeptic'
        ? { verdicts: [{ index: 0, refuted: true, reason: 'guarded' }, { index: 1, refuted: o.label.endsWith('1'), reason: 'maybe' }] }
        : undefined),
    })
    const triage = labelled(calls, 'U1 triage')[0].prompt
    assert.ok(!triage.includes('b.ts:2') && triage.includes('c.ts:3'))
  },

  'after review fixes only the fix is re-reviewed, by the checks that found something, then once in full': async () => {
    const lens = firstCalls(hasLabel('lens data r1'), { findings: [{ location: 'a.ts:1', scenario: 's', severity: 'major' }] })
    const naming = firstCalls(isTopic('naming'), topicBlock('naming', 'FAIL', ['[FAIL] §N2: a.ts:1 opaque'], ['🟠 a.ts:1: opaque name']))
    let triaged = false
    const { byId, calls } = await simulate({
      limits: { max_fix_rounds: 4 },
      answer: (p, o) => lens(p, o) ?? naming(p, o) ?? (o.agentType === 'kc-autopilot:triage' && !triaged
        ? (triaged = true, { fix: [{ finding: 'a.ts:1 s', reason: 'real' }, { finding: 'a.ts:1 opaque name', reason: 'real' }], dismiss: [] })
        : undefined),
    })
    assert.equal(byId.U1.status, 'done')
    assert.equal(byId.U1.rounds, 1)
    const preps = labelled(calls, 'U1 review prep').map(c => c.prompt.match(/--branch (\S+)/)[1])
    assert.deepEqual(preps, ['main', 'abc', 'main'], 'full, fix only, full')
    const prepIndex = labelled(calls, 'U1 review prep').map(c => calls.indexOf(c))
    const between = calls.slice(prepIndex[1], prepIndex[2])
    const topics = between.filter(c => c.agentType === 'kc-reviewer:reviewer').map(c => c.prompt.match(/^Topics: (\S+)/m)[1])
    assert.deepEqual(topics.sort(), ['correctness', 'naming', 'testing'])
    const lenses = between.filter(c => c.agentType === 'kc-autopilot:lens-reviewer').map(c => c.label)
    assert.deepEqual(lenses.sort(), ['U1 lens data r1', 'U1 lens security r1'], 'each lens asked once on the fix')
  },

  'a lens or topic with no file it applies to starts no agent': async () => {
    const { byId, calls } = await simulate({ answer: (p, o) => (o.agentType === 'kc-autopilot:review-prep' ? { ...defaultAnswer(p, o), files: ['app/models/a.rb'] } : undefined) })
    assert.equal(byId.U1.status, 'done')
    for (const lens of ['accessibility', 'type-safety', 'dependencies']) {
      assert.equal(calls.filter(c => c.label.startsWith(`U1 lens ${lens} `)).length, 0, lens)
      assert.ok(byId.U1.decisions.some(d => d.step === `lens ${lens}` && d.outcome === 'skipped'), lens)
    }
    const reviewed = topic => calls.filter(c => c.agentType === 'kc-reviewer:reviewer' && c.prompt.startsWith(`Topics: ${topic}\n`)).length
    assert.equal(reviewed('react'), 0)
    assert.equal(reviewed('rails'), 1, 'a Ruby diff gets the rails topic')
    const verify = labelled(calls, 'U1 verify')[0].prompt
    assert.ok(!verify.includes('verdicts/react.txt') && /--topics [a-z,-]*rails/.test(verify) && !/--topics [a-z,-]*react/.test(verify), 'the N/A block is not sent to the verification script')
  },

  'launch.unit_env prefixes the checks and reaches every agent with its port and index': async () => {
    const { byId, calls } = await simulate({
      units: [unit('U1', 0), unit('U2', 1)],
      answer: (p, o) => (o.agentType === 'kc-autopilot:verifier' ? passing(['AC1']) : undefined),
      config: { launch: { login: null, unit_env: 'DATABASE_URL=db_{port} TEST_ENV_NUMBER={index}', ports: { base: 4100, per_unit: 10 } } },
    })
    assert.equal(byId.U2.status, 'done')
    assert.match(labelled(calls, 'U2 checks')[0].prompt, /^env DATABASE_URL=db_4110 TEST_ENV_NUMBER=1 bash \/plugin\/scripts\/run-checks\.sh /m)
    assert.match(labelled(calls, 'U2 engineer build')[0].prompt, /^Unit environment: .*`env DATABASE_URL=db_4110 TEST_ENV_NUMBER=1`/m)
    assert.match(calls.find(c => c.label.startsWith('U1 ') && c.agentType === 'kc-autopilot:verifier').prompt, /env DATABASE_URL=db_4100 TEST_ENV_NUMBER=0/)
  },

  "the repo's own review skills run as lenses on every full review": async () => {
    const { byId, calls } = await simulate({ config: { review: { extra_agents: [], skills: ['review-be-code'] } } })
    assert.equal(byId.U1.status, 'done')
    const skillLens = calls.filter(c => c.label.startsWith('U1 lens skill:review-be-code'))
    assert.equal(skillLens.length, 1)
    assert.equal(skillLens[0].agentType, 'kc-autopilot:lens-reviewer')
    assert.match(skillLens[0].prompt, /^Lens: skill:review-be-code$/m)
  },

  // ---- app cleanup ----
  'a spent budget still stops the app': async () => {
    // 30 calls reach boot: worktree, propose, design, build, checks, review prep, 9 topics, verify, 13 lenses, boot.
    const { byId, calls } = await simulate({ limits: { max_agents_per_unit: 30 } })
    assert.equal(byId.U1.status, 'blocked:budget')
    assert.equal(labelled(calls, 'U1 stop app').length, 1)
  },

  'a line ops appends after the JSON (exit=0) does not hide it': async () => {
    const { byId } = await simulate({
      answer: firstCalls(hasLabel('boot app'), { exit_code: 0, output: '{"url":"http://127.0.0.1:4100/","port":4100,"log":"/l"}\nexit=0' }),
    })
    assert.equal(byId.U1.status, 'done')
  },

  'boot output without JSON fails the unit and still stops the app': async () => {
    const { byId, calls } = await simulate({ answer: firstCalls(hasLabel('boot app'), { exit_code: 0, output: 'starting…' }) })
    assert.equal(byId.U1.status, 'failed')
    assert.match(byId.U1.reason, /boot app printed no JSON/)
    assert.equal(labelled(calls, 'U1 stop app').length, 1)
  },

  'a stop-app failure is recorded': async () => {
    const { byId } = await simulate({ answer: firstCalls(hasLabel('stop app'), { exit_code: 1, output: 'kill: no such process' }) })
    assert.equal(byId.U1.status, 'done')
    assert.ok(byId.U1.decisions.some(d => d.step === 'stop app' && d.outcome === 'exit 1'))
  },

  // ---- design check ----
  'a pick of an approach that was not proposed is a rework': async () => {
    const { byId, calls } = await simulate({ answer: firstCalls(hasLabel('design check'), { verdict: 'pick', approach_index: 4, rationale: 'r', direction: 'd' }) })
    assert.equal(byId.U1.status, 'done')
    assert.equal(labelled(calls, 'U1 engineer propose').length, 2)
    assert.match(labelled(calls, 'U1 engineer propose')[1].prompt, /approach 4, which was not proposed/)
  },

  'a proposal with no approaches is a rework without asking staff': async () => {
    const { byId, calls } = await simulate({ answer: firstCalls(hasLabel('engineer propose'), { status: 'proposal', approaches: [], summary: 's' }) })
    assert.equal(byId.U1.status, 'done')
    assert.equal(labelled(calls, 'U1 design check 1').length, 0)
    assert.equal(labelled(calls, 'U1 design check 2').length, 1)
  },

  // ---- shipping ----
  'CI that did not finish fails the unit without an engineer round': async () => {
    const { byId, calls } = await simulate({
      answer: firstCalls(isType('shipper'), { pr_url: 'https://github.com/o/r/pull/1', body: '/b', stack: 'none', ci: 'fail', failures: 'CI did not finish: pending' }),
    })
    assert.equal(byId.U1.status, 'failed')
    assert.match(byId.U1.reason, /^CI did not finish/)
    assert.equal(labelled(calls, 'U1 engineer fix').length, 0)
  },

  // ---- dependencies and waves ----
  'a unit with several dependencies stacks on the one covering the others': async () => {
    const { byId, calls } = await simulate({ units: [unit('U1', 0), unit('U2', 1, ['U1']), unit('U3', 2, ['U1', 'U2'])] })
    assert.equal(byId.U3.status, 'done')
    assert.match(labelled(calls, 'U3 worktree')[0].prompt, / U3 ABC-1-unit-U2 ABC-1-unit-U3$/m)
    assert.match(labelled(calls, 'U3 ship')[0].prompt, /^parent_pr: https:\/\/github\.com\/o\/r\/pull\/U2$/m)
  },

  'a unit depending on independent units is a plan conflict': async () => {
    const { byId, calls } = await simulate({ units: [unit('U1', 0), unit('U2', 1), unit('U3', 2, ['U1', 'U2']), unit('U4', 3, ['U3'])] })
    assert.equal(byId.U3.status, 'blocked:plan-conflict')
    assert.equal(byId.U3.reason, 'depends on independent units U1 and U2; make one depend on the other')
    assert.equal(byId.U4.status, 'skipped')
    assert.ok(!calls.some(c => c.label.startsWith('U3') || c.label.startsWith('U4')))
  },

  'two children of one parent both stack on it': async () => {
    const { byId, calls } = await simulate({ units: [unit('U1', 0), unit('U2', 1, ['U1']), unit('U3', 2, ['U1'])] })
    for (const id of ['U2', 'U3']) {
      assert.equal(byId[id].status, 'done')
      assert.match(labelled(calls, `${id} worktree`)[0].prompt, new RegExp(` ABC-1-unit-U1 ABC-1-unit-${id}$`, 'm'))
      assert.match(labelled(calls, `${id} ship`)[0].prompt, /^parent_pr: https:\/\/github\.com\/o\/r\/pull\/U1$/m)
    }
  },

  'max_parallel_units=1 runs independent units one after the other': async () => {
    const { byId, calls } = await simulate({ units: [unit('U1', 0), unit('U2', 1)], limits: { max_parallel_units: 1 } })
    assert.equal(byId.U2.status, 'done')
    const lastU1 = calls.map(c => unitOf(c.label)).lastIndexOf('U1')
    const firstU2 = calls.map(c => unitOf(c.label)).indexOf('U2')
    assert.ok(lastU1 < firstU2, `U2 started at call ${firstU2} before U1 finished at ${lastU1}`)
  },

  'max_parallel_units=2 runs independent units together': async () => {
    const { calls } = await simulate({ units: [unit('U1', 0), unit('U2', 1)] })
    const lastU1 = calls.map(c => unitOf(c.label)).lastIndexOf('U1')
    const firstU2 = calls.map(c => unitOf(c.label)).indexOf('U2')
    assert.ok(firstU2 < lastU1)
  },
}

let failures = 0
for (const [name, run] of Object.entries(tests)) {
  try { await run(); console.log(`ok   ${name}`) }
  catch (error) { failures += 1; console.log(`FAIL ${name}\n     ${error.message.split('\n').join('\n     ')}`) }
}
process.exit(failures ? 1 : 0)
