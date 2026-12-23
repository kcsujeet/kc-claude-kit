#!/usr/bin/env node
// Records a video of a web app from a JSON list of steps: headless Chrome plays the steps with a drawn pointer,
// captions, highlights and cards, and ffmpeg writes one MP4. The steps are data: nothing in them runs as code.
// Frames come from Chrome itself, not Playwright's page.screencast, so any Playwright version a project has will do.
// Usage: record-video.mjs --help. Exit 0 recorded, 1 a step or the encoder failed, 2 a usage or setup problem.
import { spawn, spawnSync } from 'node:child_process'
import fs from 'node:fs'
import { createRequire } from 'node:module'
import os from 'node:os'
import path from 'node:path'

const USAGE = `usage: record-video.mjs <steps.json> --base-url <url> --out <folder> [options]
       record-video.mjs <steps.json> --check
  --check                  only check the steps file
  --playwright-from <dir>  a folder whose node_modules has playwright (default: the current folder)
  --storage-state <file>   a Playwright storage state, for a signed-in app
Writes <folder>/<folder name>.mp4, review.png (the whole video on one sheet) and moments/ (one full-size
frame per card, caption and highlight). A failed step leaves failure.png.`

// CSS pixels; the video has twice as many, so small text stays sharp.
const DEVICES = {
  desktop: { width: 1440, height: 810 },
  tablet: { width: 1180, height: 820 },
  phone: { width: 390, height: 844 },
}
const PIXEL_RATIO = 2
const FRAMES_PER_SECOND = 30
const STEP_TIMEOUT_MS = 15_000
const READY_TIMEOUT_MS = 60_000
const POINTER_MOVE_MS = 450
const SETTLE_MS = 250
const SEE_HOLD_MS = 600
const END_HOLD_MS = 800
const FIRST_FRAME_TIMEOUT_MS = 5000
const FIRST_FRAME_POLL_MS = 50
const WHEEL_PAUSE_MS = 32
// About 200 words a minute, a slow silent reader, after a moment to find the text.
const READING_MS_PER_WORD = 300
const READING_START_MS = 1200
const MIN_READING_MS = 2000
const TYPE_DELAY_MS = 45
const WHEEL_STEP_PX = 60
const MAX_WHEEL_STEPS = 200
// The lowest part of the screen is where captions sit, so a target is scrolled clear of it when the page allows.
const CLEAR_SHARE = 0.85
const SHEET_TILES = 20
const LARGE_FILE_MB = 10

// Each step is an object with exactly one of these keys, plus the options listed for it.
const STEP_OPTIONS = {
  open: [], click: [], fill: ['text'], select: ['value'], press: [], see: [], scrollTo: [],
  caption: ['at'], highlight: ['label', 'at'], part: ['about'], hold: [],
}
const REQUIRED_OPTIONS = { fill: ['text'], select: ['value'] }
const TOP_LEVEL_KEYS = ['start', 'ready', 'device', 'title', 'before', 'steps', 'recap']

function die(code, message) {
  console.error(`record-video: ${message}`)
  process.exit(code)
}

const isObject = (value) => typeof value === 'object' && value !== null && !Array.isArray(value)
const isText = (value) => typeof value === 'string' && value.trim() !== ''
const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms))

// How long a viewer needs to read a text.
function getReadingMs(...texts) {
  const words = texts.flat().filter(Boolean).join(' ').split(/\s+/).length
  return Math.max(MIN_READING_MS, READING_START_MS + words * READING_MS_PER_WORD)
}

function getAction(step) {
  return Object.keys(STEP_OPTIONS).find((key) => key in step)
}

function describeStep(step) {
  const action = getAction(step)
  return `${action} ${JSON.stringify(step[action])}`
}

function findStepProblems(step, place) {
  if (!isObject(step)) return [`${place}: not an object`]
  const actions = Object.keys(STEP_OPTIONS).filter((key) => key in step)
  if (actions.length !== 1) return [`${place}: needs exactly one of ${Object.keys(STEP_OPTIONS).join(', ')}`]
  const action = actions[0]
  const problems = Object.keys(step)
    .filter((key) => key !== action && !STEP_OPTIONS[action].includes(key))
    .map((key) => `${place}: ${action} has no option ${key}`)
  if (action === 'hold') {
    if (typeof step.hold !== 'number' || !(step.hold > 0)) problems.push(`${place}: hold needs a number of seconds`)
  } else if (!isText(step[action])) {
    problems.push(`${place}: ${action} needs a text`)
  }
  for (const option of STEP_OPTIONS[action]) {
    if (option in step && typeof step[option] !== 'string') problems.push(`${place}: ${option} needs a text`)
  }
  for (const option of REQUIRED_OPTIONS[action] ?? []) {
    if (!(option in step)) problems.push(`${place}: ${action} needs ${option}`)
  }
  if ('at' in step && !['top', 'bottom'].includes(step.at)) problems.push(`${place}: at is top or bottom`)
  return problems
}

function findCardProblems(card, name) {
  if (!isObject(card) || !isText(card.heading)) return [`${name}: needs a heading`]
  const isTextList = Array.isArray(card.points) && card.points.every(isText)
  if (card.points !== undefined && !isTextList) return [`${name}: points is a list of texts`]
  return []
}

function findPlanProblems(plan) {
  if (!isObject(plan)) return ['the steps file is not an object']
  const problems = Object.keys(plan).filter((key) => !TOP_LEVEL_KEYS.includes(key)).map((key) => `unknown key ${key}`)
  for (const key of ['start', 'ready']) if (!isText(plan[key])) problems.push(`${key} is missing`)
  if (plan.device !== undefined && !Object.hasOwn(DEVICES, plan.device)) problems.push(`device is one of ${Object.keys(DEVICES).join(', ')}`)
  problems.push(...findCardProblems(plan.title, 'title'))
  if (plan.recap !== undefined) problems.push(...findCardProblems(plan.recap, 'recap'))
  if (!Array.isArray(plan.steps) || plan.steps.length === 0) problems.push('steps is missing or empty')
  for (const list of ['before', 'steps']) {
    if (plan[list] === undefined) continue
    if (!Array.isArray(plan[list])) { problems.push(`${list} is not a list`); continue }
    plan[list].forEach((step, i) => problems.push(...findStepProblems(step, `${list}[${i + 1}]`)))
  }
  if (Array.isArray(plan.before) && plan.before.some((step) => isObject(step) && 'part' in step)) problems.push('before is not recorded, so it has no part')
  return problems
}

function parseArgs(argv) {
  const options = { stepsFile: '', baseUrl: '', out: '', playwrightFrom: process.cwd(), storageState: undefined, isCheck: false }
  const valueOptions = { '--base-url': 'baseUrl', '--out': 'out', '--playwright-from': 'playwrightFrom', '--storage-state': 'storageState' }
  for (let i = 0; i < argv.length; i++) {
    const arg = argv[i]
    if (arg === '--help') { console.log(USAGE); process.exit(0) }
    if (arg === '--check') options.isCheck = true
    else if (Object.hasOwn(valueOptions, arg)) {
      if (argv[i + 1] === undefined) die(2, `${arg} needs a value\n${USAGE}`)
      options[valueOptions[arg]] = argv[++i]
    } else if (arg.startsWith('--') || options.stepsFile) die(2, `unknown argument ${arg}\n${USAGE}`)
    else options.stepsFile = arg
  }
  if (!options.stepsFile) die(2, `no steps file\n${USAGE}`)
  return options
}

function readPlan(file) {
  let plan
  try {
    plan = JSON.parse(fs.readFileSync(file, 'utf8'))
  } catch (error) {
    die(2, `cannot read ${file}: ${error.message}`)
  }
  const problems = findPlanProblems(plan)
  if (problems.length) die(2, `${file} has problems:\n  ${problems.join('\n  ')}`)
  return plan
}

function loadChromium(folder) {
  const requireFrom = createRequire(path.join(path.resolve(folder), 'noop.js'))
  for (const name of ['playwright', '@playwright/test', 'playwright-core']) {
    try {
      return requireFrom(name).chromium
    } catch (error) {
      if (error.code !== 'MODULE_NOT_FOUND') throw error
    }
  }
  return die(2, `no playwright in ${path.resolve(folder)}: pass --playwright-from <a folder that has it>`)
}

async function launchChrome(chromium) {
  // The pixel ratio is a launch flag: a ratio set on the page leaves the captured frames at 1x.
  const args = [`--force-device-scale-factor=${PIXEL_RATIO}`, '--hide-scrollbars']
  try {
    return await chromium.launch({ channel: 'chrome', headless: true, args })
  } catch (chromeError) {
    return chromium.launch({ headless: true, args }).catch((bundledError) => {
      const [chromeReason, bundledReason] = [chromeError, bundledError].map((error) => error.message.split('\n')[0])
      throw new Error(`no browser started. Installed Chrome: ${chromeReason}\nPlaywright's own browser: ${bundledReason}`)
    })
  }
}

// Runs in the page. Everything drawn over the app sits in one closed shadow root in the top layer, above dialogs,
// where neither a pointer nor a selector reaches it.
function installOverlay() {
  if (window.__recordVideo || window.top !== window) return
  const COLORS = { ink: '#1f2933', paper: '#ffffff', soft: '#cbd2d9', accent: '#d64545', dim: 'rgba(31,41,51,.28)', accentSoft: 'rgba(214,69,69,.35)' }
  const FONT = 'system-ui, -apple-system, "Segoe UI", sans-serif'
  const host = document.createElement('div')
  host.setAttribute('aria-hidden', 'true')
  host.popover = 'manual'
  host.style.cssText = 'all:initial;position:fixed;inset:0;width:100vw;height:100vh;margin:0;padding:0;border:0;background:transparent;pointer-events:none;overflow:hidden'
  const root = host.attachShadow({ mode: 'closed' })
  const layers = {}

  const add = (parent, css, text) => {
    const element = document.createElement('div')
    element.style.cssText = `box-sizing:border-box;font-family:${FONT};${css}`
    if (text) element.textContent = text
    parent.append(element)
    return element
  }
  // Shown again before each drawing, so it is above a dialog opened since.
  const raise = () => {
    if (!host.isConnected) document.documentElement.append(host)
    if (host.matches(':popover-open')) host.hidePopover()
    host.showPopover()
  }
  const clear = (name) => { layers[name]?.remove(); delete layers[name] }
  const isNarrow = () => innerWidth < 600

  window.__recordVideo = {
    clear,
    caption(text, at) {
      raise(); clear('caption')
      layers.caption = add(root, `position:absolute;left:50%;transform:translateX(-50%);${at}:${isNarrow() ? 16 : 32}px;z-index:2;` +
        `width:max-content;max-width:${isNarrow() ? 'calc(100vw - 24px)' : '860px'};padding:14px 22px;border-radius:10px;background:${COLORS.ink};color:${COLORS.paper};` +
        `font-size:${isNarrow() ? 16 : 21}px;line-height:1.4;box-shadow:0 6px 24px rgba(0,0,0,.35)`, text)
    },
    highlight(box, label, at) {
      raise(); clear('highlight')
      const layer = add(root, 'position:absolute;inset:0;z-index:1')
      const gap = 6
      const frame = add(layer, `position:absolute;left:${box.x - gap}px;top:${box.y - gap}px;width:${box.width + gap * 2}px;height:${box.height + gap * 2}px;` +
        `border:3px solid ${COLORS.accent};border-radius:8px;box-shadow:0 0 0 200vmax ${COLORS.dim}`)
      if (label) {
        // Beside the box, on the asked side when there is room, so it never covers what it names.
        const tag = add(layer, `position:absolute;width:max-content;max-width:calc(100vw - 16px);padding:5px 10px;border-radius:6px;background:${COLORS.accent};color:${COLORS.paper};font-size:15px;font-weight:600`, label)
        const own = tag.getBoundingClientRect()
        const outer = frame.getBoundingClientRect()
        const above = outer.top - own.height - 6
        const below = outer.bottom + 6
        const lowestTop = innerHeight - own.height - 4
        const isBelowChosen = at === 'bottom' && below <= lowestTop
        const top = above >= 4 && !isBelowChosen ? above : Math.min(below, lowestTop)
        tag.style.top = `${top}px`
        tag.style.left = `${Math.max(8, Math.min(outer.left, innerWidth - own.width - 8))}px`
      }
      layers.highlight = layer
    },
    card({ eyebrow, heading, points = [] }) {
      raise(); clear('card')
      const card = add(root, `position:absolute;inset:0;z-index:4;display:flex;flex-direction:column;justify-content:center;padding:0 ${isNarrow() ? 28 : 140}px;background:${COLORS.ink};color:${COLORS.paper}`)
      if (eyebrow) add(card, `font-size:${isNarrow() ? 15 : 20}px;color:${COLORS.soft};margin-bottom:14px`, eyebrow)
      add(card, `font-size:${isNarrow() ? 30 : 52}px;line-height:1.2;font-weight:700;margin-bottom:24px`, heading)
      for (const point of points) {
        add(card, `font-size:${isNarrow() ? 17 : 25}px;line-height:1.45;margin-top:10px;padding-left:18px;border-left:3px solid ${COLORS.accent}`, point)
      }
      layers.card = card
    },
    pointer(from, to, duration) {
      raise(); clear('pointer')
      const dot = add(root, `position:absolute;left:-13px;top:-13px;width:26px;height:26px;z-index:3;border-radius:50%;background:${COLORS.accentSoft};border:2px solid ${COLORS.accent}`)
      layers.pointer = dot
      const toTranslate = ({ x, y }) => `translate(${x}px, ${y}px)`
      dot.style.transform = toTranslate(to)
      return dot.animate([{ transform: toTranslate(from) }, { transform: toTranslate(to) }], { duration, easing: 'ease-in-out' }).finished.then(() => undefined)
    },
    press() {
      layers.pointer?.animate([{ scale: 1 }, { scale: 0.6 }, { scale: 1 }], { duration: 220 })
    },
  }
}

class Recorder {
  constructor(page, session, size, baseUrl, framesDir) {
    Object.assign(this, { page, session, size, baseUrl })
    this.pointerAt = { x: size.width / 2, y: size.height / 2 }
    this.frames = []
    this.moments = []
    this.parts = []
    this.isRecording = false
    session.on('Page.screencastFrame', ({ data, metadata, sessionId }) => {
      session.send('Page.screencastFrameAck', { sessionId }).catch(() => {})
      if (!this.isRecording) return
      const file = path.join(framesDir, `${this.frames.length}.jpg`)
      fs.writeFileSync(file, Buffer.from(data, 'base64'))
      this.frames.push({ file, at: metadata.timestamp })
    })
  }

  async start() {
    this.isRecording = true
    await this.session.send('Page.startScreencast', { format: 'jpeg', quality: 92 })
    for (let waited = 0; this.frames.length === 0; waited += FIRST_FRAME_POLL_MS) {
      if (waited > FIRST_FRAME_TIMEOUT_MS) throw new Error('Chrome sent no frame')
      await sleep(FIRST_FRAME_POLL_MS)
    }
  }

  async stop() {
    this.endedAt = Date.now() / 1000
    this.isRecording = false
    await this.session.send('Page.stopScreencast')
  }

  getElapsedSeconds() { return this.frames.length ? Date.now() / 1000 - this.frames[0].at : 0 }

  draw(method, ...args) {
    return this.page.evaluate(([name, values]) => window.__recordVideo[name](...values), [method, args])
  }

  // Holds what is on screen, and keeps its middle as a moment to review.
  async hold(ms, name) {
    if (!this.isRecording) return
    if (name) this.moments.push({ name, at: this.getElapsedSeconds() + ms / 2000 })
    await sleep(ms)
  }

  async showCard(card, name) {
    await this.draw('card', card)
    await this.holdCard(card, name)
  }

  async holdCard(card, name) {
    await this.hold(getReadingMs(card.eyebrow, card.heading, card.points), name)
  }

  async clearNotes() {
    await this.draw('clear', 'caption')
    await this.draw('clear', 'highlight')
  }

  async find(selector) {
    const locator = this.page.locator(selector)
    await locator.waitFor({ state: 'visible', timeout: STEP_TIMEOUT_MS })
    return locator
  }

  // Scrolls with the wheel, as a person does, only as far as needed; an inner scroll area falls back to Playwright.
  async bringIntoView(locator) {
    const { width, height } = this.size
    const topMargin = height * (1 - CLEAR_SHARE)
    let lastTop
    for (let i = 0; i < MAX_WHEEL_STEPS; i++) {
      const box = await locator.boundingBox()
      if (!box) throw new Error('the element has no box on the page')
      // Once scrolling up, it goes on until the target is clear of a fixed page header, if it fits in between.
      const isRising = lastTop !== undefined && box.y > lastTop
      const hasSpare = box.height < height * CLEAR_SHARE - topMargin - WHEEL_STEP_PX
      const isAbove = box.y < 0 || (isRising && hasSpare && box.y < topMargin)
      const isUnderCaption = box.y + box.height > height * CLEAR_SHARE
      // A tall element stops here, with its top still in view.
      const hasRoomToRise = box.y > topMargin
      if ((!isAbove && !(isUnderCaption && hasRoomToRise)) || box.y === lastTop) break
      lastTop = box.y
      if (i === 0) await this.page.mouse.move(width / 2, height / 2)
      await this.page.mouse.wheel(0, isAbove ? -WHEEL_STEP_PX : WHEEL_STEP_PX)
      await sleep(WHEEL_PAUSE_MS)
    }
    await locator.scrollIntoViewIfNeeded({ timeout: STEP_TIMEOUT_MS })
    await sleep(SETTLE_MS)
    return locator.boundingBox()
  }

  async pointAt(locator) {
    const box = await this.bringIntoView(locator)
    const to = { x: box.x + box.width / 2, y: box.y + box.height / 2 }
    if (this.isRecording) await this.draw('pointer', this.pointerAt, to, POINTER_MOVE_MS)
    this.pointerAt = to
  }

  async click(selector) {
    await this.clearNotes()
    const locator = await this.find(selector)
    await this.pointAt(locator)
    await this.draw('press')
    await locator.click({ timeout: STEP_TIMEOUT_MS })
    await sleep(SETTLE_MS)
  }

  async open(target) {
    await this.page.goto(new URL(target, this.baseUrl).href, { waitUntil: 'domcontentloaded', timeout: READY_TIMEOUT_MS })
  }

  async run(step) {
    const action = getAction(step)
    const value = step[action]
    switch (action) {
      case 'open':
        await this.clearNotes()
        return this.open(value)
      case 'click':
        return this.click(value)
      case 'fill': {
        await this.click(value)
        const field = this.page.locator(value)
        await field.fill('')
        return field.pressSequentially(step.text, { delay: this.isRecording ? TYPE_DELAY_MS : 0 })
      }
      case 'select': {
        await this.clearNotes()
        const field = await this.find(value)
        await this.pointAt(field)
        await field.selectOption(step.value, { timeout: STEP_TIMEOUT_MS })
        return
      }
      case 'press':
        await this.clearNotes()
        return this.page.keyboard.press(value)
      case 'see':
        await this.find(value)
        return this.hold(SEE_HOLD_MS)
      case 'scrollTo':
        await this.clearNotes()
        await this.bringIntoView(await this.find(value))
        return
      case 'caption':
        await this.draw('caption', value, step.at ?? 'bottom')
        return this.hold(getReadingMs(value), 'caption')
      case 'highlight':
        await this.draw('clear', 'pointer')
        await this.draw('clear', 'highlight')
        await this.draw('highlight', await this.bringIntoView(await this.find(value)), step.label, step.at ?? 'top')
        return this.hold(getReadingMs(step.label), 'highlight')
      case 'part':
        await this.clearNotes()
        this.parts.push({ name: value, at: this.getElapsedSeconds() })
        await this.showCard({ heading: value, points: step.about ? [step.about] : [] }, 'part')
        return this.draw('clear', 'card')
      case 'hold':
        return this.hold(value * 1000)
      default:
        throw new Error(`no such step: ${action}`)
    }
  }
}

// Chrome sends a frame only when the page paints, so each tick of the video repeats the latest frame.
async function encode(frames, endedAt, size, outFile) {
  const startedAt = frames[0].at
  const tickCount = Math.max(1, Math.round((endedAt - startedAt) * FRAMES_PER_SECOND))
  const scale = `${size.width * PIXEL_RATIO}:${size.height * PIXEL_RATIO}`
  const ffmpeg = spawn('ffmpeg', ['-y', '-v', 'error', '-f', 'image2pipe', '-framerate', String(FRAMES_PER_SECOND), '-c:v', 'mjpeg', '-i', '-',
    '-vf', `scale=${scale}:out_range=tv,setsar=1,format=yuv420p`, '-c:v', 'libx264', '-crf', '20', '-movflags', '+faststart', outFile], { stdio: ['pipe', 'ignore', 'pipe'] })
  let errorText = ''
  ffmpeg.stderr.on('data', (chunk) => { errorText += chunk })
  ffmpeg.stdin.on('error', () => {}) // ffmpeg ended early; its exit code and text below say why
  const closed = new Promise((resolve) => ffmpeg.on('close', resolve))
  let index = 0
  let loaded = -1
  let bytes
  for (let tick = 0; tick < tickCount && ffmpeg.exitCode === null; tick++) {
    const now = startedAt + tick / FRAMES_PER_SECOND
    while (index + 1 < frames.length && frames[index + 1].at <= now) index++
    if (index !== loaded) { bytes = fs.readFileSync(frames[index].file); loaded = index }
    if (!ffmpeg.stdin.write(bytes)) await Promise.race([new Promise((resolve) => ffmpeg.stdin.once('drain', resolve)), closed])
  }
  ffmpeg.stdin.end()
  const code = await closed
  if (code !== 0) throw new Error(`ffmpeg failed: ${errorText.trim()}`)
  return tickCount / FRAMES_PER_SECOND
}

function runFfmpeg(args) {
  const result = spawnSync('ffmpeg', ['-y', '-v', 'error', ...args], { encoding: 'utf8' })
  if (result.status !== 0) throw new Error(`ffmpeg failed: ${result.stderr.trim()}`)
}

function writeReviewImages(video, seconds, moments, outDir) {
  const momentsDir = path.join(outDir, 'moments')
  fs.rmSync(momentsDir, { recursive: true, force: true })
  fs.mkdirSync(momentsDir)
  runFfmpeg(['-i', video, '-vf', `fps=${SHEET_TILES / seconds},scale=480:-2,tile=5x${SHEET_TILES / 5}:padding=6`, '-frames:v', '1', path.join(outDir, 'review.png')])
  moments.forEach(({ name, at }, i) => {
    const file = path.join(momentsDir, `${String(i + 1).padStart(2, '0')}-${name}.png`)
    runFfmpeg(['-ss', String(Math.min(at, seconds - 0.1)), '-i', video, '-frames:v', '1', file])
  })
}

function formatTime(seconds) {
  return `${Math.floor(seconds / 60)}:${String(Math.floor(seconds % 60)).padStart(2, '0')}`
}

async function record(options, plan) {
  const size = DEVICES[plan.device ?? 'desktop']
  const chromium = loadChromium(options.playwrightFrom)
  const outDir = path.resolve(options.out)
  fs.mkdirSync(outDir, { recursive: true })
  const framesDir = fs.mkdtempSync(path.join(os.tmpdir(), 'record-video-'))
  const video = path.join(outDir, `${path.basename(outDir)}.mp4`)
  const failureShot = path.join(outDir, 'failure.png')
  // An earlier recording in this folder goes first, so a failed run never leaves one that looks current.
  for (const old of [video, failureShot, path.join(outDir, 'review.png'), path.join(outDir, 'moments')]) fs.rmSync(old, { recursive: true, force: true })
  const appErrors = new Set()
  let nativeDialog
  let browser
  let page
  let place = 'opening the start page'
  try {
    browser = await launchChrome(chromium)
    const context = await browser.newContext({ viewport: null, bypassCSP: true, storageState: options.storageState })
    await context.addInitScript(installOverlay)
    page = await context.newPage()
    page.on('pageerror', (error) => appErrors.add(error.message.split('\n')[0]))
    page.on('console', (message) => { if (message.type() === 'error') appErrors.add(message.text().split('\n')[0]) })
    // The browser draws its own confirm, prompt and alert boxes outside the page, so a video cannot show them.
    page.on('dialog', (dialog) => {
      if (dialog.type() === 'beforeunload') return dialog.accept()
      nativeDialog = `${dialog.type()} "${dialog.message()}"`
      return dialog.dismiss()
    })
    const session = await context.newCDPSession(page)
    // The size is set on the page, not the window: a window has a frame, and Chrome refuses one as narrow as a phone.
    // A page ratio of 0 keeps the launch flag's.
    await session.send('Emulation.setDeviceMetricsOverride', { ...size, deviceScaleFactor: 0, mobile: false })
    const recorder = new Recorder(page, session, size, options.baseUrl, framesDir)
    const failOnNativeDialog = () => {
      if (nativeDialog) throw new Error(`the browser's own ${nativeDialog} opened, which a video cannot show; record a flow without it`)
    }
    const runAll = async (list, name) => {
      for (const [i, step] of list.entries()) {
        place = `${name}[${i + 1}] ${describeStep(step)}`
        await recorder.run(step)
        failOnNativeDialog()
      }
    }

    await recorder.open(plan.start)
    await page.locator(plan.ready).waitFor({ state: 'visible', timeout: READY_TIMEOUT_MS })
    await runAll(plan.before ?? [], 'before')

    place = 'the title card'
    await recorder.clearNotes()
    await recorder.draw('card', plan.title)
    // Painted before recording starts: Chrome's first frame is what it last painted, which was the app.
    await page.evaluate(() => new Promise((resolve) => requestAnimationFrame(() => requestAnimationFrame(resolve))))
    await recorder.start()
    await recorder.holdCard(plan.title, 'title')
    await recorder.draw('clear', 'card')
    await runAll(plan.steps, 'steps')
    await recorder.hold(END_HOLD_MS)
    if (plan.recap) {
      place = 'the recap card'
      await recorder.clearNotes()
      recorder.parts.push({ name: plan.recap.heading, at: recorder.getElapsedSeconds() })
      await recorder.showCard(plan.recap, 'recap')
    }
    await recorder.stop()
    // One can open late, after the last step's request came back.
    failOnNativeDialog()

    place = 'writing the video'
    const seconds = await encode(recorder.frames, recorder.endedAt, size, video)
    writeReviewImages(video, seconds, recorder.moments, outDir)
    const megabytes = fs.statSync(video).size / (1024 * 1024)
    console.log(`video: ${video} (${seconds.toFixed(1)} s, ${size.width * PIXEL_RATIO}x${size.height * PIXEL_RATIO}, ${megabytes.toFixed(1)} MB)`)
    if (megabytes > LARGE_FILE_MB) console.log(`note: over ${LARGE_FILE_MB} MB, which some hosts refuse; shorten the video`)
    if (recorder.parts.length) console.log(`parts: ${recorder.parts.map(({ name, at }) => `${formatTime(at)} ${name}`).join(' | ')}`)
    console.log(`review: ${path.join(outDir, 'review.png')} and ${recorder.moments.length} frames in ${path.join(outDir, 'moments')}`)
    return 0
  } catch (error) {
    console.error(`record-video: failed at ${place}: ${error.message.split('\n').slice(0, 6).join('\n  ')}`)
    const hasShot = page && await page.screenshot({ path: failureShot }).then(() => true, () => false)
    if (hasShot) console.error(`record-video: what the page showed: ${failureShot}`)
    return 1
  } finally {
    for (const error of appErrors) console.log(`app error: ${error}`)
    await browser?.close()
    fs.rmSync(framesDir, { recursive: true, force: true })
  }
}

const options = parseArgs(process.argv.slice(2))
const plan = readPlan(options.stepsFile)
if (options.isCheck) {
  console.log(`steps file ok: ${plan.steps.length} steps`)
} else {
  // localhost:3000 parses as a URL whose protocol is localhost.
  const isWebUrl = URL.canParse(options.baseUrl) && ['http:', 'https:'].includes(new URL(options.baseUrl).protocol)
  if (!options.out || !isWebUrl) die(2, `--base-url (a full http URL) and --out are needed\n${USAGE}`)
  if (options.storageState && !fs.existsSync(options.storageState)) die(2, `--storage-state: no file ${options.storageState}`)
  if (spawnSync('ffmpeg', ['-version']).error) die(2, 'ffmpeg not found: install it (macOS: brew install ffmpeg)')
  process.exitCode = await record(options, plan)
}
