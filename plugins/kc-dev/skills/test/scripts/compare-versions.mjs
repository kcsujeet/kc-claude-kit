#!/usr/bin/env node
// Does the same steps on two versions of a screen and prints every difference in what is watched.
// Usage: node compare-versions.mjs --help
import fs from 'node:fs'
import { createRequire } from 'node:module'
import path from 'node:path'
import { parseArgs } from 'node:util'

const USAGE = `Usage: node compare-versions.mjs <flows.json> --old <url> --new <url> --out <dir> [options]
  --old-storage K=V, --new-storage K=V   a localStorage entry for one version, for a switch kept there; repeatable
  --storage-state FILE     Playwright storage state, to be signed in
  --sizes WxH,...          default 1400x1000,390x844
  --dark                   ask for the dark theme
  --random N               also do N random sequences of each flow's "actions" (default 0), the same on both
  --seed N                 where the random sequences start, default 1
  --allow-writes           let requests that change data through; else they are answered 422 and only compared
  --reads REGEX            a POST address that only reads, such as /graphql
  --playwright-from DIR    a folder that has Playwright, default here
  --max-time S             default 300; a flow not reached by then is reported
flows.json: {"watch": "<selector of the part and what sits beside it>", "flows": [
  {"name": "...", "path": "/orders/new", "ready": "<selector>", "steps": [<step>, ...], "actions": [<step>, ...]}]}
step: {"click"|"hover": "<selector>"}, {"type": "text"}, {"press": "Tab"}, {"wait": 500};
  with "fast": true the next step follows at once. A selector is Playwright's.
Writes <dir>/report.txt: one line D<n> per difference, and a screenshot of both. Answer each under it, or in
report.txt.answers: "D3 ok: <why it is right>". check-tried.sh reads it.
Exits 0 when nothing differs, 1 when something does, 2 on a usage error.`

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

// Runs in the page: everything watched, down to each element's box, text, state and computed style.
const measure = (selector) => {
  // These repeat the box.
  const REPEATED = /^(inline-size|block-size|width|height|perspective-origin|transform-origin)$/
  const withoutIds = (value) => value.replace(/[_:«]r_?[a-z0-9]+[_:»]/g, 'ID')
  const parts = {}
  document.querySelectorAll(selector).forEach((root, index) => {
    const visit = (element, place) => {
      const box = element.getBoundingClientRect()
      const part = { box: [box.x, box.y, box.width, box.height].map(Math.round).join(' ') }
      for (const { name, value } of element.attributes) if (name !== 'class' && name !== 'style') part[`@${name}`] = withoutIds(value)
      for (const name of ['value', 'checked', 'disabled']) if (name in element) part[name] = String(element[name])
      part.text = [...element.childNodes].filter((node) => node.nodeType === 3).map((node) => node.data).join('')
      part.focused = String(element === document.activeElement)
      const style = getComputedStyle(element)
      for (const name of style) if (!REPEATED.test(name)) part[name] = withoutIds(style.getPropertyValue(name))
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

// Waits until two readings in a row agree, so a slow answer is not taken for a difference.
const settle = async (page, selector) => {
  let last = ''
  for (let round = 0; round < 25; round++) {
    await page.waitForTimeout(150)
    const parts = await page.evaluate(measure, selector)
    const now = JSON.stringify(parts)
    if (now === last) return parts
    last = now
  }
  return page.evaluate(measure, selector)
}

const describe = (step) => Object.entries(step).filter(([key]) => key !== 'fast').map(([key, value]) => `${key} ${value}`).join(' ')

const act = async (page, step) => {
  if (step.click) await page.locator(step.click).first().click()
  else if (step.hover) await page.locator(step.hover).first().hover()
  else if (step.type) await page.keyboard.type(step.type)
  else if (step.press) await page.keyboard.press(step.press)
  else if (step.wait) await page.waitForTimeout(step.wait)
  else throw new Error(`unknown step ${JSON.stringify(step)}`)
}

const listDifferences = (before, after) => {
  const differences = []
  for (const place of new Set([...Object.keys(before), ...Object.keys(after)])) {
    const [one, other] = [before[place], after[place]]
    if (!one || !other) {
      differences.push(`${place}: only in the ${one ? 'old' : 'new'} one`)
      continue
    }
    const names = [...new Set([...Object.keys(one), ...Object.keys(other)])].filter((name) => one[name] !== other[name])
    if (names.length) differences.push(`${place}: ${names.map((name) => `${name} "${one[name] ?? ''}" -> "${other[name] ?? ''}"`).join('; ')}`)
  }
  return differences
}

const { values: options, positionals } = readOptions()
if (options.help) {
  console.log(USAGE)
  process.exit(0)
}
if (positionals.length !== 1 || !options.old || !options.new || !options.out) stop(USAGE)
const plan = JSON.parse(fs.readFileSync(positionals[0], 'utf8'))
if (!plan.watch || !plan.flows?.length) stop(`${positionals[0]} needs "watch" and "flows"`)
const sizes = options.sizes.split(',').map((size) => size.split('x').map(Number))
if (sizes.some(([width, height]) => !(width > 0 && height > 0))) stop('--sizes looks like 1400x1000,390x844')
const versions = [
  { name: 'old', url: options.old, storage: options['old-storage'] },
  { name: 'new', url: options.new, storage: options['new-storage'] }
]
const reads = options.reads && new RegExp(options.reads)
const deadline = Date.now() + Number(options['max-time']) * 1000
fs.mkdirSync(options.out, { recursive: true })
const browser = await findChromium(options['playwright-from']).launch({ channel: 'chrome' })
const problems = []
let stepCount = 0
let watchedCount = 0

const open = async (version, flow, [width, height]) => {
  const context = await browser.newContext({
    viewport: { width, height }, reducedMotion: 'reduce', colorScheme: options.dark ? 'dark' : 'light', storageState: options['storage-state']
  })
  await context.addInitScript((entries) => {
    for (const entry of entries) localStorage.setItem(entry.slice(0, entry.indexOf('=')), entry.slice(entry.indexOf('=') + 1))
  }, version.storage)
  const page = await context.newPage()
  page.setDefaultTimeout(10000)
  const seen = { errors: [], writes: [] }
  page.on('pageerror', (error) => seen.errors.push(error.message))
  await page.route('**/*', (route) => {
    const request = route.request()
    // A path that starts with two underscores belongs to the development server, not the app.
    const isOfDevServer = new URL(request.url()).pathname.startsWith('/__')
    if (isOfDevServer || ['GET', 'HEAD', 'OPTIONS'].includes(request.method()) || reads?.test(request.url())) return route.continue()
    seen.writes.push(`${request.method()} ${new URL(request.url()).pathname} ${request.postData() ?? ''}`)
    if (options['allow-writes']) return route.continue()
    const origin = request.headers().origin ?? '*'
    return route.fulfill({ status: 422, contentType: 'application/json', body: '{}', headers: { 'access-control-allow-origin': origin, 'access-control-allow-credentials': 'true' } })
  })
  await page.goto(new URL(flow.path, version.url).href)
  await page.locator(flow.ready ?? plan.watch).first().waitFor()
  return { page, context, seen }
}

const compare = async (label, flow, size, steps, isRandom) => {
  if (Date.now() > deadline) return problems.push(`${label}: not run, the time was up`)
  const opened = []
  let done = 'opened'
  try {
    for (const version of versions) opened.push(await open(version, flow, size))
    for (const [index, step] of [undefined, ...steps].entries()) {
      if (step) {
        // A random step may have nothing to click just now, which is only a difference when one version can.
        const failures = await Promise.all(opened.map(({ page }) => act(page, step).then(() => '', (error) => error.message.split('\n')[0])))
        done = isRandom ? steps.slice(0, index).map(describe).join(', ') : `step ${index}, ${describe(step)}`
        if (Boolean(failures[0]) !== Boolean(failures[1])) return problems.push(`${label}: ${done}: failed on the ${failures[0] ? 'old' : 'new'} one only: ${failures[0] || failures[1]}`)
        if (failures[0] && !isRandom) return problems.push(`${label}: ${done}: failed on both: ${failures[0]}`)
        if (step.fast && index < steps.length) continue
      }
      stepCount++
      const [before, after] = await Promise.all(opened.map(({ page }) => settle(page, plan.watch)))
      watchedCount = Math.max(watchedCount, Object.keys(before).length)
      const differences = listDifferences(before, after)
      for (const kind of ['errors', 'writes']) {
        const [one, other] = opened.map(({ seen }) => seen[kind].splice(0).join(' | '))
        if (one !== other) differences.push(`${kind}: "${one}" -> "${other}"`)
      }
      if (!differences.length) continue
      const shot = `D${problems.length + 1}`
      await Promise.all(opened.map(({ page }, side) => page.screenshot({ path: path.join(options.out, `${shot}-${versions[side].name}.png`) })))
      // Differences that stay would be repeated at each step, and a random run that has parted says nothing more.
      for (const difference of differences) problems.push(`${label}: ${done}: ${difference}`)
      return undefined
    }
  } catch (error) {
    problems.push(`${label}: not run after ${done}: ${error.message.split('\n')[0]}`)
  } finally {
    await Promise.all(opened.map(({ context }) => context.close()))
  }
  return undefined
}

try {
  for (const size of sizes) {
    for (const flow of plan.flows) {
      const label = `${flow.name} ${size.join('x')}${options.dark ? ' dark' : ''}`
      await compare(label, flow, size, flow.steps ?? [], false)
      for (let run = 0; flow.actions?.length && run < Number(options.random); run++) {
        const seed = Number(options.seed) + run
        const random = makeRandom(seed)
        const steps = Array.from({ length: 12 }, () => flow.actions[Math.floor(random() * flow.actions.length)])
        await compare(`${label} seed ${seed}`, flow, size, steps, true)
      }
    }
  }
} finally {
  await browser.close()
}

const report = path.join(options.out, 'report.txt')
const summary = `compared ${plan.flows.length} flows at ${sizes.length} sizes, ${stepCount} steps, ${watchedCount} elements watched: ${problems.length} differences`
fs.writeFileSync(report, `${[summary, ...problems.map((problem, index) => `D${index + 1} ${problem}`)].join('\n')}\n`)
console.log(fs.readFileSync(report, 'utf8') + report)
process.exit(problems.length ? 1 : 0)
