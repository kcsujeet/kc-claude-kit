#!/usr/bin/env node
// Does the same steps on two versions of a screen and prints every difference in what is watched.
// Usage: node compare-versions.mjs --help
import { execFileSync } from 'node:child_process'
import fs from 'node:fs'
import { createRequire } from 'node:module'
import path from 'node:path'
import { parseArgs } from 'node:util'

const USAGE = `Usage: node compare-versions.mjs <flows.json> --old <url> --new <url> --out <dir> [options]
Run it from the repo: the report names its commit. An address may hold a path or a query that picks the version.
  --old-storage K=V, --new-storage K=V   a localStorage entry for one version, for a switch kept there; repeatable
  --storage-state FILE     Playwright storage state, to be signed in
  --sizes WxH,...          default 1400x1000,390x844
  --dark                   ask for the dark theme
  --random N               also do N random sequences of each flow's "actions" (default 0), the same on both
  --seed N                 where the random sequences start, default 1
  --allow-writes           let requests that change data through; else they are answered 422 and only compared
  --reads REGEX            a POST address that only reads, such as /graphql
  --playwright-from DIR    a folder that has Playwright, default here
  --max-time S             default 300; what was not reached by then is reported
flows.json: {"watch": "<CSS selector of the part and what sits beside it>", "flows": [
  {"name": "...", "path": "/orders/new", "ready": "<selector>", "steps": [<step>, ...], "actions": [<step>, ...]}]}
step: {"click"|"hover": "<selector>"}, {"type": "text"}, {"press": "Tab"}, {"wait": 500}, {"see": "<selector>"};
  with "fast": true the next step follows at once. These selectors are Playwright's.
  "see" says what should be right by then. It is the only thing that finds a fault both versions have.
Writes <dir>/report.txt: one line D<n> per difference, each named once, and a screenshot of both. Answer each under it,
or in report.txt.answers: "D3 ok: <which one is better for the person using it, and why>". check-tried.sh reads it.
Exits 0 when nothing differs, 1 when something does, 2 when it could not compare.`

const stop = (message) => {
  console.error(message)
  process.exit(2)
}

const readOptions = () => {
  const text = { type: 'string' }
  const list = { type: 'string', multiple: true, default: [] }
  const flag = { type: 'boolean' }
  try {
    return parseArgs({
      allowPositionals: true,
      options: {
        old: text, new: text, out: text, 'old-storage': list, 'new-storage': list, 'storage-state': text, reads: text,
        sizes: { ...text, default: '1400x1000,390x844' }, random: { ...text, default: '0' }, seed: { ...text, default: '1' },
        'playwright-from': { ...text, default: '.' }, 'max-time': { ...text, default: '300' },
        dark: flag, 'allow-writes': flag, help: flag
      }
    })
  } catch (error) {
    return stop(`${error.message}\n${USAGE}`)
  }
}

const findChromium = (folder) => {
  const requireFrom = createRequire(path.join(path.resolve(folder), 'noop.js'))
  for (const name of ['playwright', '@playwright/test', 'playwright-core']) {
    try {
      return requireFrom(name).chromium
    } catch {
      // try the next name
    }
  }
  return stop(`Playwright not found from ${folder}: pass --playwright-from <a folder that has it>`)
}

// The same seed gives the same sequence, so a difference can be played again.
const makeRandom = (seed) => () => {
  seed = (seed + 0x6d2b79f5) | 0
  let mixed = Math.imul(seed ^ (seed >>> 15), 1 | seed)
  mixed = (mixed + Math.imul(mixed ^ (mixed >>> 7), 61 | mixed)) ^ mixed
  return ((mixed ^ (mixed >>> 14)) >>> 0) / 4294967296
}

const launchChrome = async (chromium) => {
  try {
    return await chromium.launch({ channel: 'chrome' })
  } catch (chromeError) {
    return chromium.launch().catch((error) => stop(`no browser started: ${chromeError.message.split('\n')[0]}; ${error.message.split('\n')[0]}`))
  }
}

// Runs in the page: everything watched, down to each element's box, text, state and computed style.
const measure = ([selector, address]) => {
  // These repeat the box.
  const REPEATED = /^(inline-size|block-size|width|height|perspective-origin|transform-origin)$/
  // React's generated ids, and the address of this version, differ without meaning anything.
  const clean = (value) => value.replaceAll(address, 'ADDRESS/').replaceAll(location.origin, 'ADDRESS').replace(/:[rR][0-9a-z]+:|«[rR][0-9a-z]+»|_[rR]_[0-9a-z]+_/g, 'ID')
  const parts = {}
  const readStyle = (part, element, pseudo = '') => {
    const style = getComputedStyle(element, pseudo)
    if (pseudo && ['none', 'normal'].includes(style.content)) return
    for (const name of style) if (pseudo || !REPEATED.test(name)) part[`${pseudo}${pseudo && ' '}${name}`] = clean(style.getPropertyValue(name))
  }
  document.querySelectorAll(selector).forEach((root, index) => {
    const visit = (element, place) => {
      const box = element.getBoundingClientRect()
      const part = { box: [box.x, box.y, box.width, box.height].map(Math.round).join(' ') }
      for (const { name, value } of element.attributes) if (name !== 'class' && name !== 'style') part[`@${name}`] = clean(value)
      for (const name of ['value', 'checked', 'disabled']) if (name in element) part[name] = String(element[name])
      part.text = [...element.childNodes].filter((node) => node.nodeType === 3).map((node) => node.data).join('')
      part.focused = String(element === document.activeElement)
      for (const pseudo of ['', '::before', '::after']) readStyle(part, element, pseudo)
      parts[place] = part
      const count = {}
      for (const child of element.children) {
        const tag = child.tagName.toLowerCase()
        count[tag] = (count[tag] ?? 0) + 1
        visit(child, `${place} > ${tag}${count[tag]}`)
      }
    }
    visit(root, `${root.tagName.toLowerCase()}#${index + 1}`)
  })
  return parts
}

// Waits until nothing is loading and nothing has changed for a while, so a slow answer is neither missed nor taken for a
// difference. The last step waits longest: a save or a message may come a second later.
const settle = async ({ page, seen, address }, isLast) => {
  const quietTime = isLast ? 1500 : 400
  const giveUpAt = Date.now() + 10000
  let last = ''
  let quietSince = Date.now()
  while (Date.now() < giveUpAt) {
    const parts = await page.evaluate(measure, [plan.watch, address])
    const now = JSON.stringify([parts, seen.writes.length])
    if (now !== last || seen.loading.size) quietSince = Date.now()
    if (Date.now() - quietSince >= quietTime) return { parts, isSettled: true }
    last = now
    await page.waitForTimeout(100)
  }
  return { parts: await page.evaluate(measure, [plan.watch, address]), isSettled: false }
}

const describe = (step) => Object.entries(step).filter(([key]) => key !== 'fast').map(([key, value]) => `${key} ${value}`).join(' ')

const STEPS = ['click', 'hover', 'type', 'press', 'wait', 'see']

const act = async (page, step) => {
  if (step.click) await page.locator(step.click).first().click()
  else if (step.hover) await page.locator(step.hover).first().hover()
  else if (step.type) await page.keyboard.type(step.type)
  else if (step.press) await page.keyboard.press(step.press)
  else if (step.wait) await page.waitForTimeout(step.wait)
  else await page.locator(step.see).first().waitFor({ timeout: 2000 })
}

// Each difference once: one that stays would be repeated at every step.
const listDifferences = (before, after, known) => {
  const differences = []
  for (const place of new Set([...Object.keys(before), ...Object.keys(after)])) {
    const [one, other] = [before[place], after[place]]
    const found = !one || !other
      ? [`only in the ${one ? 'old' : 'new'} one`]
      : [...new Set([...Object.keys(one), ...Object.keys(other)])].filter((name) => one[name] !== other[name])
        .map((name) => `${name} "${one[name] ?? ''}" -> "${other[name] ?? ''}"`)
    const isNew = found.filter((text) => !known.has(`${place} ${text}`))
    for (const text of isNew) known.add(`${place} ${text}`)
    if (isNew.length) differences.push(`${place}: ${isNew.join('; ')}`)
  }
  return differences
}

const { values: options, positionals } = readOptions()
if (options.help) {
  console.log(USAGE)
  process.exit(0)
}
if (positionals.length !== 1 || !options.old || !options.new || !options.out) stop(USAGE)
// An old report, or an answer to one, must not pass for this run's.
const report = path.join(options.out, 'report.txt')
fs.mkdirSync(options.out, { recursive: true })
fs.rmSync(report, { force: true })
if (fs.existsSync(`${report}.answers`)) fs.renameSync(`${report}.answers`, `${report}.answers.previous`)

const readPlan = (file) => {
  try {
    return JSON.parse(fs.readFileSync(file, 'utf8'))
  } catch (error) {
    return stop(`cannot read ${file}: ${error.message}`)
  }
}
const plan = readPlan(positionals[0])
if (!plan.watch || !plan.flows?.length) stop(`${positionals[0]} needs "watch" and "flows"`)
for (const step of plan.flows.flatMap((flow) => [...(flow.steps ?? []), ...(flow.actions ?? [])])) {
  if (STEPS.filter((name) => step[name]).length !== 1) stop(`a step does one of ${STEPS.join(', ')}: ${JSON.stringify(step)}`)
}
const sizes = options.sizes.split(',').map((size) => size.split('x').map(Number))
if (sizes.some(([width, height]) => !(width > 0 && height > 0))) stop('--sizes looks like 1400x1000,390x844')
const [randomRuns, firstSeed, maxTime] = ['random', 'seed', 'max-time'].map((name) => (/^\d+$/.test(options[name]) ? Number(options[name]) : stop(`--${name} takes a whole number`)))
if (randomRuns && !plan.flows.some((flow) => flow.actions?.length)) stop('--random needs a flow with "actions"')
for (const entry of [...options['old-storage'], ...options['new-storage']]) if (!/^[^=]+=/.test(entry)) stop(`a storage entry looks like name=value: ${entry}`)
const versions = [
  { name: 'old', url: options.old, storage: options['old-storage'] },
  { name: 'new', url: options.new, storage: options['new-storage'] }
]
if (options.old === options.new && String(versions[0].storage) === String(versions[1].storage)) stop('both versions are the same address and storage: nothing would be compared')
const reads = options.reads && new RegExp(options.reads)
const deadline = Date.now() + maxTime * 1000
const browser = await launchChrome(findChromium(options['playwright-from']))
const problems = []
let stepCount = 0
let watchedCount = 0

// The flow's page under this version's address, which may hold a path or a query of its own.
const getAddress = (version, flow) => {
  const base = new URL(version.url)
  if (!base.pathname.endsWith('/')) base.pathname += '/'
  const address = new URL(flow.path.replace(/^\//, ''), base)
  for (const [name, value] of base.searchParams) if (!address.searchParams.has(name)) address.searchParams.append(name, value)
  return { page: address.href, base: `${base.origin}${base.pathname}` }
}

const open = async (version, flow, [width, height]) => {
  const context = await browser.newContext({
    // A service worker would answer requests before they can be held back.
    serviceWorkers: 'block',
    viewport: { width, height }, reducedMotion: 'reduce', colorScheme: options.dark ? 'dark' : 'light', storageState: options['storage-state']
  })
  await context.addInitScript((entries) => {
    if (window !== window.top) return
    for (const entry of entries) localStorage.setItem(entry.slice(0, entry.indexOf('=')), entry.slice(entry.indexOf('=') + 1))
  }, version.storage)
  const seen = { errors: [], writes: [], loading: new Set() }
  // A path that starts with two underscores belongs to the development server, not the app.
  const isOfDevServer = (request) => new URL(request.url()).pathname.startsWith('/__')
  context.on('request', (request) => { if (!isOfDevServer(request) && ['fetch', 'xhr', 'script', 'stylesheet'].includes(request.resourceType())) seen.loading.add(request) })
  for (const event of ['requestfinished', 'requestfailed']) context.on(event, (request) => seen.loading.delete(request))
  // On the context, so a tab the page opens is held back too.
  await context.route('**/*', (route) => {
    const request = route.request()
    if (isOfDevServer(request) || ['GET', 'HEAD', 'OPTIONS'].includes(request.method()) || reads?.test(request.url())) return route.continue()
    const boundary = /boundary=([^;]+)/.exec(request.headers()['content-type'] ?? '')?.[1]
    const body = request.postData() ?? ''
    seen.writes.push(`${request.method()} ${new URL(request.url()).pathname} ${boundary ? body.replaceAll(boundary, 'BOUNDARY') : body}`)
    if (options['allow-writes']) return route.continue()
    const origin = request.headers().origin ?? '*'
    return route.fulfill({ status: 422, contentType: 'application/json', body: '{}', headers: { 'access-control-allow-origin': origin, 'access-control-allow-credentials': 'true' } })
  })
  const page = await context.newPage()
  page.on('pageerror', (error) => seen.errors.push(error.message))
  const address = getAddress(version, flow)
  try {
    await page.goto(address.page)
    await page.locator(flow.ready ?? plan.watch).first().waitFor({ timeout: 10000 })
  } catch (error) {
    await context.close()
    throw new Error(`the ${version.name} one did not open: ${error.message.split('\n')[0]}`)
  }
  return { page, context, seen, address: address.base }
}

// Returns what it found. Steps after one that failed are named, since nothing says how they compare.
const compare = async (flow, size, steps, isRandom, known) => {
  const found = []
  const opened = []
  let done = 'opened'
  const stopAt = (index, reason) => {
    found.push(`${done}: ${reason}`)
    const left = steps.slice(index).map(describe).join(', ')
    if (left && !isRandom) found.push(`not compared, after that: ${left}`)
    return found
  }
  if (Date.now() > deadline) return stopAt(0, 'not run, the time was up')
  try {
    for (const version of versions) opened.push(await open(version, flow, size))
    for (const { page } of opened) page.setDefaultTimeout(isRandom ? 1500 : 10000)
    let ranCount = 0
    for (const [index, step] of [undefined, ...steps].entries()) {
      const isLast = index === steps.length
      if (step) {
        if (Date.now() > deadline) return stopAt(index - 1, 'the time was up')
        const failures = await Promise.all(opened.map(({ page }) => act(page, step).then(() => '', (error) => error.message.split('\n')[0])))
        done = isRandom ? steps.slice(0, index).map(describe).join(', ') : `step ${index}, ${describe(step)}`
        const failure = failures[0] || failures[1]
        const failedOn = failures[0] && failures[1] ? 'both' : `the ${failures[0] ? 'old' : 'new'} one only`
        // What should be right and is not: say so and go on.
        if (failure && step.see) found.push(`${done}: not seen on ${failedOn}`)
        // A random step may have nothing to click just now, which is only a difference when one version can.
        else if (failure && !(isRandom && failedOn === 'both')) return stopAt(index, `failed on ${failedOn}: ${failure}`)
        if (!failure) ranCount++
        if (step.fast && !isLast) continue
      }
      stepCount++
      const [before, after] = await Promise.all(opened.map((version) => settle(version, isLast)))
      const count = Object.keys(before.parts).length
      watchedCount = Math.max(watchedCount, count)
      const differences = listDifferences(before.parts, after.parts, known)
      if (!count && !Object.keys(after.parts).length) differences.push('nothing that "watch" names is on either one')
      if (!before.isSettled || !after.isSettled) differences.push(`still loading or changing after 10 s on the ${before.isSettled ? 'new' : 'old'} one`)
      for (const kind of ['errors', 'writes']) {
        const [one, other] = opened.map(({ seen }) => seen[kind].splice(0).join(' | '))
        if (one !== other) differences.push(`${kind}: "${one}" -> "${other}"`)
      }
      if (!differences.length) continue
      const shot = `D${problems.length + found.length + 1}`
      await Promise.all(opened.map(({ page }, side) => page.screenshot({ path: path.join(options.out, `${shot}-${versions[side].name}.png`) })))
      found.push(...differences.map((difference) => `${done}: ${difference}`))
      // Two pages that have parted say nothing more to the same random steps.
      if (isRandom) return found
    }
    if (isRandom && !ranCount) found.push(`${done}: none of these steps could be done on either one`)
    return found
  } catch (error) {
    return stopAt(0, `not finished: ${error.message.split('\n')[0]}`)
  } finally {
    await Promise.all(opened.map(({ context }) => context.close()))
  }
}

try {
  for (const size of sizes) {
    for (const flow of plan.flows) {
      const label = `${flow.name} ${size.join('x')}${options.dark ? ' dark' : ''}`
      const known = new Set()
      const add = (name, found) => problems.push(...found.map((text) => `${name}: ${text}`))
      add(label, await compare(flow, size, flow.steps ?? [], false, known))
      for (let run = 0; flow.actions?.length && run < randomRuns; run++) {
        const random = makeRandom(firstSeed + run)
        const steps = Array.from({ length: 12 }, () => flow.actions[Math.floor(random() * flow.actions.length)])
        add(`${label} seed ${firstSeed + run}`, await compare(flow, size, steps, true, known))
      }
    }
  }
} finally {
  await browser.close()
}

const getCommit = () => {
  try {
    return execFileSync('git', ['rev-parse', 'HEAD'], { encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'] }).trim()
  } catch {
    return 'unknown'
  }
}
const summary = `compared ${plan.flows.length} flows at ${sizes.length} sizes, ${stepCount} steps, ${watchedCount} elements watched: ${problems.length} differences
commit ${getCommit()}, old ${options.old}, new ${options.new}`
fs.writeFileSync(report, `${[summary, ...problems.map((problem, index) => `D${index + 1} ${problem}`)].join('\n')}\n`)
console.log(`${fs.readFileSync(report, 'utf8')}${report}\nThis shows where the two part, not that the old one was right. A fault both have is a fault of the new one.`)
process.exit(problems.length ? 1 : 0)
