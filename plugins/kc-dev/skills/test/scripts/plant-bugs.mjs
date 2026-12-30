#!/usr/bin/env node
// Breaks the lines a change added, one at a time, runs their tests after each, and lists every break no test noticed.
// Passing tests say the code works today; this says whether they would tell you when it stops.
//
// Usage: node plant-bugs.mjs --run "<test command>" [--base <ref>] [--seconds <n>] [--only <path>]...
//   --run      runs only the tests of the changed code. It has to pass before anything is broken.
//   --base     what the change is compared with (default origin/HEAD, else origin/main, main or master).
//   --seconds  how long to go on (default 60). When there is no time for every break, they are spread over the files.
//   --only     break only this file, or the files in this folder. Repeatable.
//
// The files are changed where they are, one at a time, and put back after each run, also on Ctrl-C and on an error. If
// the machine stops halfway, the next run puts the file back first. Do not edit the code while it runs.
// Prints `missed <path>:<line>: <old> => <new>` per unnoticed break, then a line with the counts.
// A missed break needs a verdict: a check is missing, or the line makes no difference to anyone.
// Exits 0 when every break was noticed, 1 when one was missed, 2 on a usage error, when the tests fail before anything
// is broken, or when there is nothing to break.
import { execFileSync, spawn } from 'node:child_process'
import { existsSync, readFileSync, rmSync, writeFileSync } from 'node:fs'
import { join, resolve } from 'node:path'

const NAME = 'plant-bugs.mjs'
const stop = (message) => {
  console.error(`${NAME}: ${message}`)
  process.exit(2)
}

const options = { run: '', base: '', seconds: 60, only: [] }
const words = process.argv.slice(2)
while (words.length > 0) {
  const flag = words.shift()
  const value = words.shift()
  if (!['--run', '--base', '--seconds', '--only'].includes(flag) || !value) stop('usage: --run "<test command>" [--base <ref>] [--seconds <n>] [--only <path>]...')
  if (flag === '--only') options.only.push(value.replace(/\/$/, ''))
  else options[flag.slice(2)] = flag === '--seconds' ? Number(value) : value
}
if (!options.run) stop('--run "<test command>" is needed')
if (!(options.seconds > 0)) stop('--seconds takes a number above 0')

const git = (...args) => execFileSync('git', args, { encoding: 'utf8', maxBuffer: 1 << 28, stdio: ['ignore', 'pipe', 'ignore'] })
const tryGit = (...args) => { try { return git(...args).trim() } catch { return '' } }
const root = tryGit('rev-parse', '--show-toplevel')
if (!root) stop('run it inside a git repository')

// What is broken right now, kept on disk so that a stopped machine cannot leave it behind.
const journal = resolve(tryGit('rev-parse', '--absolute-git-dir'), 'plant-bugs.json')
const putBack = () => {
  if (!existsSync(journal)) return
  const { file, original, broken } = JSON.parse(readFileSync(journal, 'utf8'))
  const current = existsSync(file) ? readFileSync(file, 'utf8') : ''
  if (current === broken) writeFileSync(file, original)
  else if (current !== original) stop(`${file} was edited while it was broken. The break is in ${journal}: take it out by hand, then delete that file.`)
  rmSync(journal)
}
putBack()

const CODE = /\.(js|jsx|ts|tsx|mjs|cjs|vue|svelte|rb|py|go|java|kt|php|cs|rs|swift)$/
const NOT_BROKEN = /(\.(test|spec|stories|config|d)\.[A-Za-z]+$|_(test|spec)\.[A-Za-z]+$|(^|\/)test_[^/]*\.py$|(^|\/)(test|tests|spec|__tests__|__mocks__|e2e|migrate|migrations|dist|build)\/)/
// After these a line goes on with the one above it, so taking it out breaks the syntax, not the behaviour.
const GOES_ON = /([=(,:?&|[+]|=>|\breturn)\s*$/
const NOT_CODE = /^\s*(class\s+[\w:]+\s+<\s|\/\/|\/?\*|#|import\b|export\s+(\*|\{|type\b|interface\b)|from\b|require\b|type\b|interface\b|\}?\s*$)/

// Each way to break a line: what it looks for in the code, and what it puts there.
const BREAKS = [
  [/(?<![=!<>])(===|==)(?!=)/, (found) => (found === '===' ? '!==' : '!=')],
  [/!==?/, (found) => (found === '!==' ? '===' : '==')],
  [/ (<=|>=|<|>) /, (found) => ({ ' < ': ' >= ', ' > ': ' <= ', ' <= ': ' > ', ' >= ': ' < ' })[found]],
  [/ (&&|\|\||\?\?) /, (found) => (found === ' && ' ? ' || ' : ' && ')],
  [/\b(true|false|True|False)\b/, (found) => ({ true: 'false', false: 'true', True: 'False', False: 'True' })[found]],
  [/ (and|or) /, (found) => (found === ' and ' ? ' or ' : ' and ')],
  [/ [+-] /, (found) => (found === ' + ' ? ' - ' : ' + ')],
  [/\bif \((?=[A-Za-z_$])(?=.*\)( \{)?$)/, () => 'if (!'],
  [/(?<![\w.#$-])\d+(?![\w.%-])/, (found) => String(Number(found) + 1)],
  // A call that stands alone does something; without it, someone should notice.
  [/^\s*(await )?[A-Za-z_$][\w$.?]*\(.*\);?$/, () => '']
]

// A Ruby line that only declares or calls something, written without brackets (`validates :total, presence: true`).
// Words that open, close or steer a block are left alone: without them the file does not load.
const RUBY_CALL = /^\s*(?!(?:alias|begin|break|case|class|def|else|elsif|end|ensure|for|if|in|module|next|redo|require|require_relative|rescue|retry|return|super|then|undef|unless|until|when|while|yield)\b)[a-z_]\w*[?!]? (?:[A-Z:'"@[]|(?!(?:and|or|if|unless|while|until|rescue|do|in)\b)\w).*$/
const RUBY_GOES_ON = /(?:[,({[|\\&+]|\bdo)\s*$/
const isRubyCall = (path, code) => path.endsWith('.rb') && RUBY_CALL.test(code) && !RUBY_GOES_ON.test(code)

// A list of plain items on one line. Not one a value is unpacked into (`const [open, setOpen] =`), and not the list
// that ends a hook (`}, [open, count])`), which a test seldom can notice.
const LIST = /(?<!\}, )\[([^[\](){}]+,[^[\](){}]+)\](?!\s*=(?!=))/
// The line once for each item, without that item.
const listWithoutEachItem = (text, code) => {
  const found = code.match(LIST)
  if (!found) return []
  const start = found.index + 1
  const items = []
  let from = start
  for (const item of found[1].split(',')) {
    items.push(text.slice(from, from + item.length).trim())
    from += item.length + 1
  }
  if (items.some((item) => !item)) return []
  return items.map((_, left) => text.slice(0, start) + items.filter((_item, at) => at !== left).join(', ') + text.slice(start + found[1].length))
}

// The same line with everything inside quotes blanked, so that only code is broken.
const blankTexts = (line) => line.replace(/(['"`])(?:\\.|(?!\1).)*\1/g, (text) => text[0] + '\u0000'.repeat(text.length - 2) + text[0])

const listAddedLines = () => {
  const base = options.base || ['origin/HEAD', 'origin/main', 'origin/master', 'main', 'master'].find((ref) => tryGit('rev-parse', '-q', '--verify', `${ref}^{commit}`))
  const start = base && tryGit('merge-base', base, 'HEAD')
  if (!start) stop('cannot find what the change is compared with; name it with --base')
  const added = []
  let path = ''
  let line = 0
  for (const row of git('-C', root, '-c', 'core.quotePath=false', 'diff', '-U0', '--no-color', '--no-ext-diff', '--no-renames', '--src-prefix=a/', '--dst-prefix=b/', start).split('\n')) {
    const header = row.match(/^@@ -\S+ \+(\d+)/)
    if (header) line = Number(header[1])
    else if (row.startsWith('+++ ')) path = row.slice(6).replace(/\t$/, '')
    else if (row.startsWith('+')) added.push({ path, line: line++, text: row.slice(1) })
  }
  return added
}

const getLineAbove = (path, line) => readFileSync(join(root, path), 'utf8').split('\n')[line - 2] ?? ''

const listBreaks = () => listAddedLines().flatMap(({ path, line, text }) => {
  const isWanted = options.only.length === 0 || options.only.some((only) => path === only || path.startsWith(`${only}/`))
  if (!isWanted || !CODE.test(path) || NOT_BROKEN.test(path) || NOT_CODE.test(text)) return []
  const code = blankTexts(text)
  const withoutItem = listWithoutEachItem(text, code).map((broken) => ({ path, line, text, broken }))
  const withoutCall = isRubyCall(path, code) && !GOES_ON.test(getLineAbove(path, line)) ? [{ path, line, text, broken: '' }] : []
  const swapped = BREAKS.flatMap(([pattern, replace]) => {
    const found = code.match(pattern)
    if (!found) return []
    const broken = text.slice(0, found.index) + replace(found[0]) + text.slice(found.index + found[0].length)
    if (!broken.trim() && GOES_ON.test(getLineAbove(path, line))) return []
    return [{ path, line, text, broken }]
  })
  return [...swapped, ...withoutItem, ...withoutCall]
})

// Breaks far apart come first, so that a short run still sees every part of the change.
const spread = (list) => {
  const order = []
  const queue = [[0, list.length]]
  while (queue.length > 0) {
    const [from, to] = queue.shift()
    if (from >= to) continue
    const middle = (from + to) >> 1
    order.push(list[middle])
    queue.push([from, middle], [middle + 1, to])
  }
  return order
}

let running
const killTests = () => { try { if (running) process.kill(-running.pid, 'SIGKILL') } catch { /* it has ended */ } }
// The command gets its own process group, so that stopping it leaves nothing behind.
const runTests = (limit) => new Promise((done) => {
  const started = Date.now()
  let output = ''
  let isSlow = false
  running = spawn('/bin/sh', ['-c', options.run], { detached: true, stdio: ['ignore', 'pipe', 'pipe'] })
  const timer = limit && setTimeout(() => { isSlow = true; killTests() }, limit)
  const keep = (chunk) => { output = (output + chunk).slice(-4000) }
  running.stdout.on('data', keep)
  running.stderr.on('data', keep)
  running.on('close', (code) => {
    clearTimeout(timer)
    killTests()
    running = undefined
    done({ hasPassed: code === 0 && !isSlow, took: Date.now() - started, output })
  })
})

const leave = (code) => { killTests(); putBack(); process.exit(code) }
for (const [signal, code] of [['SIGINT', 130], ['SIGTERM', 143], ['SIGHUP', 129]]) process.on(signal, () => leave(code))
process.on('uncaughtException', (error) => { console.error(error); leave(2) })

const breaks = spread(listBreaks())
if (breaks.length === 0) stop('the change adds no line this can break')
const deadline = Date.now() + options.seconds * 1000
const whole = await runTests()
if (!whole.hasPassed) stop(`the tests fail before anything is broken:\n${whole.output}`)

let tried = 0
let missed = 0
for (const { path, line, text, broken } of breaks) {
  if (tried > 0 && Date.now() + whole.took > deadline) break
  const file = join(root, path)
  const original = readFileSync(file, 'utf8')
  const lines = original.split('\n')
  if (lines[line - 1] !== text) continue
  lines[line - 1] = broken
  const changed = lines.join('\n')
  writeFileSync(journal, JSON.stringify({ file, original, broken: changed }))
  writeFileSync(file, changed)
  // Tests that hang noticed it too.
  const { hasPassed } = await runTests(whole.took * 3 + 5000)
  putBack()
  tried++
  if (hasPassed) {
    missed++
    console.log(`missed ${path}:${line}: ${text.trim()} => ${broken.trim() || '(removed)'}`)
  }
}
console.log(`${tried} of ${breaks.length} breaks tried, ${tried - missed} noticed, ${missed} missed`)
process.exit(missed > 0 ? 1 : 0)
