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
import { fileURLToPath } from 'node:url'

const USAGE = `usage: record-video.mjs <steps.json> --base-url <url> --out <folder> [options]
       record-video.mjs <steps.json> --check [--silent]
  --check                  only check the steps file
  --playwright-from <dir>  a folder whose node_modules has playwright (default: the current folder)
  --storage-state <file>   a Playwright storage state, for a signed-in app
  --silent                 no narration; otherwise the steps file has to say what to do (see below)
  --voice <engine[:name]>  kokoro or say, and one of its voices (default: $RECORD_VIDEO_VOICE, else kokoro
                           where installed, else say)
Writes <folder>/<folder name>.mp4, review.png (the whole video on one sheet) and moments/ (one full-size
frame per card, caption and highlight). A failed step leaves failure.png.
A narrated video is a walkthrough: it needs "say" on title, recap, each part and each highlight, and on each
action unless the step just before it says it, naming the control by its label. More than 5 seconds without a
voice fails the recording.`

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
const POINTER_MOVE_MS = 600
// A moment on the target before the click, so the viewer sees what is about to be pressed.
const AIM_MS = 200
const SETTLE_MS = 250
const SEE_HOLD_MS = 800
// The app alone after a card, before anything is drawn over it or moves.
const APP_BEAT_MS = 800
// The last state stays long enough to be seen as the result, then the video fades out.
const END_HOLD_MS = 1500
const BLANK_HOLD_MS = 300
const FIRST_FRAME_TIMEOUT_MS = 5000
const FIRST_FRAME_POLL_MS = 50
const WHEEL_PAUSE_MS = 32
// 240 words a minute, after a moment to find the text.
const READING_MS_PER_WORD = 250
const READING_START_MS = 1000
const MIN_READING_MS = 2000
// A viewer stops watching a still picture: a card is skimmed, a caption is one sentence beside the app.
const MAX_CARD_MS = 4000
const MAX_NOTE_MS = 5000
const TYPE_DELAY_MS = 45
const WHEEL_STEP_PX = 60
const MAX_WHEEL_STEPS = 200
// The lowest part of the screen is where captions sit, so a target is scrolled clear of it when the page allows.
const CLEAR_SHARE = 0.85
const SHEET_TILES = 20
const LARGE_FILE_MB = 10
// A breath after the voice ends, before the next thing moves.
const AFTER_SPEECH_MS = 400
const SAY_WORDS_PER_MINUTE = 180
// Two short lines at most, so the subtitle is read without leaving the app for long.
const SUBTITLE_MAX_CHARS = 80
// Each is drawn in a see-through band this tall, enough for three lines on a phone.
const SUBTITLE_BAND_HEIGHT = 96
// Clear of a video player's controls, which cover about the bottom tenth.
const SUBTITLE_RAISE_SHARE = 0.12
// The Kokoro voice has its own Python environment under this folder, with its model files beside it.
const VOICES_DIR = process.env.RECORD_VIDEO_TTS ?? path.join(os.homedir(), '.local', 'share', 'record-video-tts')
const KOKORO_VOICE = 'af_heart'
// The look. A theme/theme.json beside the scripts folder replaces any of these, and names a logo for the cards.
const PLAIN_THEME = {
  card: '#1f2933', panel: '#1f2933', soft: '#cbd2d9', accent: '#d64545', mark: '#d64545',
  dim: 'rgba(31,41,51,.28)', accentSoft: 'rgba(214,69,69,.35)',
  font: 'system-ui, -apple-system, "Segoe UI", sans-serif',
}

// Each step is an object with exactly one of these keys, plus the options listed for it.
const STEP_OPTIONS = {
  open: [], click: [], fill: ['text'], select: ['value'], press: [], see: [], scrollTo: [],
  caption: ['at'], highlight: ['label', 'at'], part: ['about'], hold: [],
}
// Any step can also carry what the narrator says while it happens.
for (const options of Object.values(STEP_OPTIONS)) options.push('say')
const REQUIRED_OPTIONS = { fill: ['text'], select: ['value'] }
const TOP_LEVEL_KEYS = ['start', 'ready', 'device', 'title', 'before', 'steps', 'recap']

function die(code, message) {
  console.error(`record-video: ${message}`)
  process.exit(code)
}

const isObject = (value) => typeof value === 'object' && value !== null && !Array.isArray(value)
const isText = (value) => typeof value === 'string' && value.trim() !== ''
const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms))

// How long a text stays up: its reading time, within limits.
function getReadingMs(maxMs, ...texts) {
  const words = texts.flat().filter(Boolean).join(' ').split(/\s+/).length
  return Math.min(maxMs, Math.max(MIN_READING_MS, READING_START_MS + words * READING_MS_PER_WORD))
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
  if (card.say !== undefined && !isText(card.say)) return [`${name}: say needs a text`]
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

function readTheme() {
  const folder = path.join(path.dirname(fileURLToPath(import.meta.url)), '..', 'theme')
  const file = path.join(folder, 'theme.json')
  if (!fs.existsSync(file)) return PLAIN_THEME
  const theme = { ...PLAIN_THEME, ...JSON.parse(fs.readFileSync(file, 'utf8')) }
  if (theme.logo) theme.logo = `data:image/svg+xml;base64,${fs.readFileSync(path.join(folder, theme.logo)).toString('base64')}`
  return theme
}

// The steps a tester has to do themselves; the voice must have told them.
const ACTIONS = ['open', 'click', 'fill', 'select', 'press']
// A longer silence is reported: the viewer is watching something nobody explains.
const MAX_SILENCE_SECONDS = 5

// The words a step's control goes by on screen: its accessible name, its text, the value picked or the key pressed.
// A step found only by id, class or test id has none, and is not checked for one.
function getControlWords(step) {
  const action = getAction(step)
  const target = step[action]
  const quoted = [...target.matchAll(/(?:name=|has-text\()(["'])(.*?)\1/g)].map((match) => match[2])
  const byText = target.match(/(?:^|>> )text=["']?([^"'>]+)/)?.[1]
  const names = action === 'press' ? [target] : [...quoted, byText, action === 'select' ? step.value : undefined]
  const words = names.filter(Boolean).join(' ').toLowerCase().match(/[\p{L}\p{N}]+/gu) ?? []
  return words.filter((word) => !FILLER_WORDS.includes(word))
}
const FILLER_WORDS = ['a', 'an', 'and', 'the', 'to', 'of', 'on', 'in', 'for']

// A sentence covers its step and the actions after it, until the video turns to something else. A part's card does
// not: it is gone by the time the action happens.
function findNarrationProblems(plan) {
  const problems = ['title', 'recap'].filter((name) => plan[name] && !isText(plan[name].say)).map((name) => `${name}: needs say`)
  // What has been said since the video last turned to something else.
  let told = ''
  plan.steps.forEach((step, i) => {
    const action = getAction(step)
    const place = `steps[${i + 1}] ${describeStep(step)}`
    if (['part', 'highlight'].includes(action) && !step.say) problems.push(`${place}: needs say`)
    if (['part', 'open', 'caption', 'highlight'].includes(action)) told = ''
    if (step.say && action !== 'part') told += ` ${step.say.toLowerCase()}`
    if (!ACTIONS.includes(action)) return
    if (!told) return problems.push(`${place}: needs say, or one on the action just before it`)
    const words = getControlWords(step)
    // From the start of a word, so "edit" is in "editing" and not in "credit".
    const isNamed = words.length === 0 || words.some((word) => new RegExp(`(?<![\\p{L}\\p{N}])${word}`, 'u').test(told))
    if (!isNamed) problems.push(`${place}: what is said never names it; use its label, "${words.join(' ')}"`)
  })
  return problems
}

// The stretches with no voice that are too long, as "0:06 to 0:14".
function findSilences(narration, seconds) {
  const silences = []
  let quietFrom = 0
  for (const { at, length } of [...narration, { at: seconds, length: 0 }]) {
    if (at - quietFrom > MAX_SILENCE_SECONDS) silences.push(`${formatTime(quietFrom)} to ${formatTime(at)}`)
    quietFrom = at + length
  }
  return silences
}

// What the narrator says: the script's own words, else what is written on screen.
const getCardSpeech = (card) => card.say ?? card.heading
const getStepSpeech = (step) => step.say ?? step.caption ?? step.label ?? step.part

function getSpokenTexts(plan) {
  return [getCardSpeech(plan.title), ...plan.steps.map(getStepSpeech), plan.recap && getCardSpeech(plan.recap)].filter(Boolean)
}

const KOKORO_PYTHON = path.join(VOICES_DIR, 'kokoro', 'bin', 'python')

function runVoice(command, args, options) {
  const result = spawnSync(command, args, { encoding: 'utf8', ...options })
  if (result.status !== 0) throw new Error(`${path.basename(command)} failed: ${(result.error?.message ?? result.stderr).trim().split('\n').at(-1)}`)
  return result.stdout
}

function pickVoice(asked) {
  const [engine, name] = (asked ?? '').split(':')
  if (engine && !['kokoro', 'say'].includes(engine)) die(2, '--voice starts with kokoro or say')
  const hasKokoro = fs.existsSync(KOKORO_PYTHON)
  if (engine === 'kokoro' && !hasKokoro) die(2, `--voice kokoro: not installed in ${VOICES_DIR}`)
  if (engine === 'say' || !hasKokoro) return { engine: 'say', name }
  return { engine: 'kokoro', name: name || KOKORO_VOICE }
}

// Every clip is made before recording starts, so making one never freezes the video.
function speakTexts(texts, voice, folder) {
  const items = [...new Set(texts)].map((text, i) => ({ text, file: path.join(folder, `speech-${i}.wav`) }))
  if (voice.engine === 'say') {
    if (spawnSync('say', ['-v', '?']).error) { console.log('note: no narration, this machine has no voice'); return new Map() }
    const voiceArgs = voice.name ? ['-v', voice.name] : []
    for (const { text, file } of items) runVoice('say', ['-o', file, '--data-format=LEI16@22050', '-r', String(SAY_WORDS_PER_MINUTE), ...voiceArgs], { input: text })
  } else {
    const job = { voice: voice.name, models: path.join(VOICES_DIR, 'kokoro-models'), items }
    const speaker = fileURLToPath(new URL('speak.py', import.meta.url))
    runVoice(KOKORO_PYTHON, ['-I', speaker], { input: JSON.stringify(job) })
  }
  return new Map(items.map(({ text, file }) => {
    const seconds = runVoice('ffprobe', ['-v', 'error', '-show_entries', 'format=duration', '-of', 'csv=p=0', file])
    return [text, { file, ms: Number(seconds) * 1000 }]
  }))
}

// What is said, cut at sentence ends and line length, each piece up for its share of its clip by its length.
function splitIntoSubtitles({ subtitle, at, length }) {
  const pieces = ['']
  for (const word of subtitle.trim().split(/\s+/)) {
    const piece = pieces.at(-1)
    const isFull = piece !== '' && (`${piece} ${word}`.length > SUBTITLE_MAX_CHARS || /[.?!]$/.test(piece))
    if (isFull) pieces.push(word)
    else pieces[pieces.length - 1] = piece ? `${piece} ${word}` : word
  }
  const total = pieces.join('').length
  let said = 0
  return pieces.filter(Boolean).map((text) => {
    const from = at + (said / total) * length
    said += text.length
    return { text, from, until: at + (said / total) * length }
  })
}

// ffmpeg is not always built to draw text, so the browser draws each subtitle as a picture of the strip.
async function drawSubtitles(context, narration, size, folder) {
  const subtitles = narration.flatMap(splitIntoSubtitles)
  const page = await context.newPage()
  const session = await context.newCDPSession(page)
  await session.send('Emulation.setDeviceMetricsOverride', { width: size.width, height: SUBTITLE_BAND_HEIGHT, deviceScaleFactor: 0, mobile: false })
  await page.setContent(`<body style="margin:0;height:100vh;display:flex;align-items:flex-end;justify-content:center;color:#fff;` +
    `font:${size.width < 600 ? 15 : 22}px/1.35 system-ui,sans-serif;text-align:center">` +
    `<div style="margin:0 12px;padding:8px 16px;border-radius:8px;background:rgba(0,0,0,.68)"></div></body>`)
  for (const [i, subtitle] of subtitles.entries()) {
    await page.locator('div').evaluate((element, text) => { element.textContent = text }, subtitle.text)
    subtitle.file = path.join(folder, `subtitle-${i}.png`)
    await page.screenshot({ path: subtitle.file, omitBackground: true })
  }
  await page.close()
  return subtitles
}

// Lays each clip over the video at the second it was said, with its subtitle.
function addNarration(video, narration, subtitles, size, folder) {
  if (!narration.length) return
  const silent = path.join(folder, 'silent.mp4')
  fs.copyFileSync(video, silent)
  const inputs = [...narration, ...subtitles].flatMap(({ file }) => ['-i', file])
  const delays = narration.map(({ at }, i) => `[${i + 1}]adelay=${Math.round(at * 1000)}:all=1[a${i}]`)
  const labels = narration.map((_, i) => `[a${i}]`).join('')
  const mix = `${labels}amix=inputs=${narration.length}:normalize=0,apad[voice]`
  const bandSize = `${size.width * PIXEL_RATIO}:${SUBTITLE_BAND_HEIGHT * PIXEL_RATIO}`
  const raised = Math.round(size.height * SUBTITLE_RAISE_SHARE) * PIXEL_RATIO
  const shown = subtitles.map(({ from, until }, i) => `[${narration.length + i + 1}]scale=${bandSize}[s${i}];` +
    `[v${i}][s${i}]overlay=0:H-h-${raised}:enable='between(t,${from.toFixed(3)},${until.toFixed(3)})'[v${i + 1}]`)
  runFfmpeg(['-i', silent, ...inputs, '-filter_complex', [...delays, mix, '[0:v]null[v0]', ...shown].join(';'),
    '-map', `[v${subtitles.length}]`, '-map', '[voice]', '-c:v', 'libx264', '-crf', '21', '-pix_fmt', 'yuv420p',
    '-c:a', 'aac', '-shortest', '-movflags', '+faststart', video])
}

function parseArgs(argv) {
  const options = { stepsFile: '', baseUrl: '', out: '', playwrightFrom: process.cwd(), storageState: undefined, voice: undefined, isSilent: false, isCheck: false }
  const valueOptions = { '--base-url': 'baseUrl', '--out': 'out', '--playwright-from': 'playwrightFrom', '--storage-state': 'storageState', '--voice': 'voice' }
  for (let i = 0; i < argv.length; i++) {
    const arg = argv[i]
    if (arg === '--help') { console.log(USAGE); process.exit(0) }
    if (arg === '--check') options.isCheck = true
    else if (arg === '--silent') options.isSilent = true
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
function installOverlay(theme) {
  if (window.__recordVideo || window.top !== window) return
  const PAPER = '#ffffff'
  const FONT = theme.font
  // Nothing appears or leaves in one frame.
  const NOTE_FADE_MS = 250
  const CARD_FADE_MS = 450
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
    hideDevBadge()
    if (host.matches(':popover-open')) host.hidePopover()
    host.showPopover()
  }
  // A framework's own badge is not part of the app being shown.
  const badgeStyle = document.createElement('style')
  badgeStyle.textContent = 'nextjs-portal{display:none!important}'
  const hideDevBadge = () => { if (!badgeStyle.isConnected) document.documentElement.append(badgeStyle) }
  // From the start of each page, before anything is drawn on it.
  addEventListener('DOMContentLoaded', hideDevBadge)
  const fadeIn = (element, duration) => element.animate([{ opacity: 0 }, { opacity: 1 }], { duration }).finished.then(() => undefined)
  const clear = async (name) => {
    const layer = layers[name]
    if (!layer) return
    delete layers[name]
    const duration = name === 'card' ? CARD_FADE_MS : NOTE_FADE_MS
    await layer.animate([{ opacity: 1 }, { opacity: 0 }], { duration, fill: 'forwards' }).finished
    layer.remove()
  }
  const isNarrow = () => innerWidth < 600

  window.__recordVideo = {
    clear,
    async caption(text, at) {
      await clear('caption')
      raise()
      layers.caption = add(root, `position:absolute;left:50%;transform:translateX(-50%);${at}:${isNarrow() ? 16 : 32}px;z-index:2;` +
        `width:max-content;max-width:${isNarrow() ? 'calc(100vw - 24px)' : '860px'};padding:14px 22px;border-radius:10px;background:${theme.panel};color:${PAPER};` +
        `font-size:${isNarrow() ? 16 : 21}px;line-height:1.4;box-shadow:0 6px 24px rgba(0,0,0,.35)`, text)
      return fadeIn(layers.caption, NOTE_FADE_MS)
    },
    async highlight(box, label, at) {
      await clear('highlight')
      raise()
      const layer = add(root, 'position:absolute;inset:0;z-index:1')
      const gap = 6
      const frame = add(layer, `position:absolute;left:${box.x - gap}px;top:${box.y - gap}px;width:${box.width + gap * 2}px;height:${box.height + gap * 2}px;` +
        `border:3px solid ${theme.accent};border-radius:8px;box-shadow:0 0 0 200vmax ${theme.dim}`)
      if (label) {
        // Beside the box, on the asked side when there is room, so it never covers what it names.
        const tag = add(layer, `position:absolute;width:max-content;max-width:calc(100vw - 16px);padding:5px 10px;border-radius:6px;background:${theme.accent};color:${PAPER};font-size:15px;font-weight:600`, label)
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
      return fadeIn(layer, NOTE_FADE_MS)
    },
    // With no texts it is the blank screen the video ends on. The first card is not faded in: it is the video's still.
    async card({ eyebrow, heading, points = [] }, isFadedIn) {
      // A card that follows a card fades in over it, so the app never flashes between the two.
      const previous = layers.card
      raise()
      const card = add(root, `position:absolute;inset:0;z-index:4;display:flex;flex-direction:column;justify-content:center;padding:0 ${isNarrow() ? 28 : 140}px;background:${theme.card};color:${PAPER}`)
      if (eyebrow) add(card, `font-size:${isNarrow() ? 15 : 20}px;color:${theme.soft};margin-bottom:14px`, eyebrow)
      if (heading) add(card, `font-size:${isNarrow() ? 30 : 52}px;line-height:1.2;font-weight:700;margin-bottom:24px`, heading)
      for (const point of points) {
        add(card, `font-size:${isNarrow() ? 17 : 25}px;line-height:1.45;margin-top:10px;padding-left:18px;border-left:3px solid ${theme.mark}`, point)
      }
      layers.card = card
      if (heading && theme.logo) {
        const logo = document.createElement('img')
        logo.src = theme.logo
        logo.style.cssText = `position:absolute;left:${isNarrow() ? 28 : 140}px;top:${isNarrow() ? 32 : 64}px;height:${isNarrow() ? 32 : 44}px`
        card.append(logo)
        await logo.decode()
      }
      if (isFadedIn) await fadeIn(card, CARD_FADE_MS)
      previous?.remove()
    },
    pointer(from, to, duration) {
      raise()
      const isNew = !layers.pointer
      layers.pointer ??= add(root, `position:absolute;left:-13px;top:-13px;width:26px;height:26px;z-index:3;border-radius:50%;background:${theme.accentSoft};border:2px solid ${theme.accent}`)
      const dot = layers.pointer
      if (isNew) fadeIn(dot, NOTE_FADE_MS)
      const toTranslate = ({ x, y }) => `translate(${x}px, ${y}px)`
      dot.style.transform = toTranslate(to)
      return dot.animate([{ transform: toTranslate(from) }, { transform: toTranslate(to) }], { duration, easing: 'ease-in-out' }).finished.then(() => undefined)
    },
    press() {
      return layers.pointer?.animate([{ scale: 1 }, { scale: 0.6 }, { scale: 1 }], { duration: 220 }).finished.then(() => undefined)
    },
  }
}

class Recorder {
  constructor(page, session, size, baseUrl, framesDir, clips) {
    Object.assign(this, { page, session, size, baseUrl, clips })
    this.narration = []
    this.speakingUntil = 0
    this.pointerAt = { x: size.width / 2, y: size.height / 2 }
    this.frames = []
    this.moments = []
    this.parts = []
    this.isRecording = false
    session.on('Page.screencastFrame', ({ data, metadata, sessionId }) => {
      session.send('Page.screencastFrameAck', { sessionId }).catch(() => {})
      if (!this.isRecording) return
      const file = path.join(framesDir, `${this.frames.length}.png`)
      fs.writeFileSync(file, Buffer.from(data, 'base64'))
      this.frames.push({ file, at: metadata.timestamp })
    })
  }

  async start() {
    this.isRecording = true
    await this.session.send('Page.startScreencast', { format: 'png' })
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

  // Starts a sentence and lets the steps go on while it is said. One sentence never talks over another.
  async speak(text, isOnScreen = false) {
    const clip = this.isRecording && this.clips.get(text)
    if (!clip) return
    await this.finishSpeaking()
    const at = this.getElapsedSeconds()
    this.narration.push({ file: clip.file, at, length: clip.ms / 1000, subtitle: isOnScreen ? '' : text })
    this.speakingUntil = at + (clip.ms + AFTER_SPEECH_MS) / 1000
  }

  async finishSpeaking() {
    if (this.isRecording) await sleep(Math.max(0, this.speakingUntil - this.getElapsedSeconds()) * 1000)
  }

  // Holds a text on screen for its reading time, and until the voice has said its part.
  async present(ms, name, spoken, isOnScreen) {
    await this.speak(spoken, isOnScreen)
    await this.hold(ms, name)
    await this.finishSpeaking()
  }

  async showCard(card, name) {
    await this.finishSpeaking()
    await this.draw('card', card, true)
    await this.holdCard(card, name)
  }

  // The small line above the heading is a label, not something to read first.
  async holdCard(card, name) {
    await this.present(getReadingMs(MAX_CARD_MS, card.heading, card.points), name, getCardSpeech(card))
  }

  async leaveCard() {
    await this.draw('clear', 'card')
    await this.hold(APP_BEAT_MS)
  }

  async clearNotes() {
    await Promise.all([this.draw('clear', 'caption'), this.draw('clear', 'highlight')])
  }

  async fadeOut() {
    await this.draw('card', {}, true)
    await this.hold(BLANK_HOLD_MS)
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
    await this.hold(AIM_MS)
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
    const isWritten = ['caption', 'highlight', 'part'].includes(action)
    // A new note waits for the voice; an action is done while the voice describes it.
    if (isWritten) await this.finishSpeaking()
    else await this.speak(step.say)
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
        await this.hold(SEE_HOLD_MS)
        // What is there to see stays until it has been described.
        return this.finishSpeaking()
      case 'scrollTo':
        await this.clearNotes()
        await this.bringIntoView(await this.find(value))
        return
      case 'caption':
        await this.draw('caption', value, step.at ?? 'bottom')
        // A caption read as written is its own subtitle.
        return this.present(getReadingMs(MAX_NOTE_MS, value), 'caption', getStepSpeech(step), getStepSpeech(step) === value)
      case 'highlight':
        await this.draw('clear', 'pointer')
        await this.draw('clear', 'highlight')
        await this.draw('highlight', await this.bringIntoView(await this.find(value)), step.label, step.at ?? 'top')
        return this.present(getReadingMs(MAX_NOTE_MS, step.label), 'highlight', getStepSpeech(step))
      case 'part':
        await this.clearNotes()
        this.parts.push({ name: value, at: this.getElapsedSeconds() })
        await this.showCard({ heading: value, points: step.about ? [step.about] : [], say: step.say }, 'part')
        return this.leaveCard()
      case 'hold':
        return this.hold(value * 1000)
      default:
        throw new Error(`no such step: ${action}`)
    }
  }
}

// Frames are lossless: JPEG ones turned soft shading and dark fills into visible stripes.
// Chrome sends a frame only when the page paints, so each tick of the video repeats the latest frame.
async function encode(frames, endedAt, size, outFile) {
  const startedAt = frames[0].at
  const tickCount = Math.max(1, Math.round((endedAt - startedAt) * FRAMES_PER_SECOND))
  const scale = `${size.width * PIXEL_RATIO}:${size.height * PIXEL_RATIO}`
  const ffmpeg = spawn('ffmpeg', ['-y', '-v', 'error', '-f', 'image2pipe', '-framerate', String(FRAMES_PER_SECOND), '-c:v', 'png', '-i', '-',
    '-vf', `scale=${scale}:out_range=tv,setsar=1,format=yuv420p`, '-c:v', 'libx264', '-crf', '18', '-movflags', '+faststart', outFile], { stdio: ['pipe', 'ignore', 'pipe'] })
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

async function record(options, plan, voice) {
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
  let context
  let place = 'opening the start page'
  try {
    place = 'making the narration'
    const clips = options.isSilent ? new Map() : speakTexts(getSpokenTexts(plan), voice, framesDir)
    place = 'opening the start page'
    browser = await launchChrome(chromium)
    context = await browser.newContext({ viewport: null, bypassCSP: true, storageState: options.storageState })
    await context.addInitScript(installOverlay, readTheme())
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
    const recorder = new Recorder(page, session, size, options.baseUrl, framesDir, clips)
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
    if (!plan.steps[0].part) await recorder.leaveCard()
    await runAll(plan.steps, 'steps')
    await recorder.finishSpeaking()
    await recorder.hold(END_HOLD_MS)
    if (plan.recap) {
      place = 'the recap card'
      await recorder.clearNotes()
      recorder.parts.push({ name: plan.recap.heading, at: recorder.getElapsedSeconds() })
      await recorder.showCard(plan.recap, 'recap')
    } else {
      await recorder.fadeOut()
    }
    await recorder.stop()
    // One can open late, after the last step's request came back.
    failOnNativeDialog()

    place = 'writing the video'
    const seconds = await encode(recorder.frames, recorder.endedAt, size, video)
    const subtitles = await drawSubtitles(context, recorder.narration.filter(({ subtitle }) => subtitle), size, framesDir)
    addNarration(video, recorder.narration, subtitles, size, framesDir)
    writeReviewImages(video, seconds, recorder.moments, outDir)
    const megabytes = fs.statSync(video).size / (1024 * 1024)
    console.log(`video: ${video} (${seconds.toFixed(1)} s, ${size.width * PIXEL_RATIO}x${size.height * PIXEL_RATIO}, ${megabytes.toFixed(1)} MB)`)
    const silences = recorder.narration.length ? findSilences(recorder.narration, seconds) : []
    if (megabytes > LARGE_FILE_MB) console.log(`note: over ${LARGE_FILE_MB} MB, which some hosts refuse; shorten the video`)
    if (recorder.parts.length) console.log(`parts: ${recorder.parts.map(({ name, at }) => `${formatTime(at)} ${name}`).join(' | ')}`)
    console.log(`review: ${path.join(outDir, 'review.png')} and ${recorder.moments.length} frames in ${path.join(outDir, 'moments')}`)
    if (!silences.length) return 0
    console.error(`record-video: silent: ${silences.join(', ')}: add say to the steps shown then and record again (the video is kept to look at)`)
    return 1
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
const narrationProblems = options.isSilent ? [] : findNarrationProblems(plan)
if (narrationProblems.length) die(2, `${options.stepsFile} does not tell the viewer what to do (--silent for no voice):\n  ${narrationProblems.join('\n  ')}`)
if (options.isCheck) {
  console.log(`steps file ok: ${plan.steps.length} steps`)
} else {
  // localhost:3000 parses as a URL whose protocol is localhost.
  const isWebUrl = URL.canParse(options.baseUrl) && ['http:', 'https:'].includes(new URL(options.baseUrl).protocol)
  if (!options.out || !isWebUrl) die(2, `--base-url (a full http URL) and --out are needed\n${USAGE}`)
  if (options.storageState && !fs.existsSync(options.storageState)) die(2, `--storage-state: no file ${options.storageState}`)
  if (spawnSync('ffmpeg', ['-version']).error) die(2, 'ffmpeg not found: install it (macOS: brew install ffmpeg)')
  const voice = options.isSilent ? undefined : pickVoice(options.voice ?? process.env.RECORD_VIDEO_VOICE)
  process.exitCode = await record(options, plan, voice)
}
