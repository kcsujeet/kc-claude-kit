import { describe, expect, mock, test } from 'claude-code/testing'

import { formatModel, formatRemaining } from '../hooks/format'
import { drawOutlinePill } from '../hooks/outline-pill'
import { getUsageTone } from '../hooks/tones'

const HOUR = 3_600_000

describe('format', () => {
  test('model', async () => {
    expect([
      formatModel('claude-opus-5-5'),
      formatModel('claude-haiku-4-5-20251001'),
      formatModel('claude-sonnet-5-5[1m]'),
      formatModel('some-gateway-model'),
    ]).toEqual(['Opus 5.5', 'Haiku 4.5', 'Sonnet 5.5 1M', 'some-gateway-model'])
  })

  test('remaining time', async () => {
    const now = 0
    expect([
      formatRemaining(2 * HOUR + 40 * 60_000, now),
      formatRemaining(31 * HOUR, now),
      formatRemaining(12 * 60_000, now),
    ]).toEqual(['2h 40m', '1d 7h', '12m'])
  })

  test('usage tone: ink below 70%, a warning from 70%, critical from 90%', async () => {
    expect([getUsageTone(69), getUsageTone(70), getUsageTone(89), getUsageTone(90), getUsageTone(100)]).toEqual([
      'ink',
      'warning',
      'warning',
      'critical',
      'critical',
    ])
  })
})

describe('outline pill', () => {
  test('grows with its text and stays 22 pixels high', async () => {
    const short = drawOutlinePill([{ text: 'main', tone: 'ink' }])
    const long = drawOutlinePill([{ text: 'main-with-more', tone: 'ink' }])

    expect([short.width, long.width]).toEqual([51, 124])
    expect(long.source).toContain(`width="${long.width}" height="22"`)
  })

  test('escapes a branch name that holds markup, and keeps it plain for a screen reader', async () => {
    const pill = drawOutlinePill([{ text: 'fix/a&b<c', tone: 'ink' }])

    expect(pill.source).toContain('fix/a&amp;b&lt;c')
    expect(pill.alt).toBe('fix/a&b<c')
  })

  test('makes room for full-width characters', async () => {
    expect(drawOutlinePill([{ text: '注文一覧', tone: 'ink' }]).width).toBe(70)
  })

  test('colors a tone for a light page and for a dark one', async () => {
    const { source } = drawOutlinePill([{ text: '92%', tone: 'critical' }])
    const [light, dark] = source.split('@media (prefers-color-scheme: dark)')

    expect(source).toContain('<tspan class="critical">92%</tspan>')
    expect(light).toContain('.critical { fill: #a3141c }')
    expect(dark).toContain('.critical { fill: #ff8a8a }')
  })
})

const BRANCH_RESULT = { exitCode: 0, stdout: 'feat/usage-band\n', stderr: '', isStdoutTruncated: false, isStderrTruncated: false }

// Core's own drawing; in this band core draws nothing.
const EMPTY_BAND = { type: 'engine', ref: 0 } as const
// What the plugins beneath draw in the shared band.
const THUMBNAILS = { type: 'Text', props: {}, children: ['[Image #1]'] } as const

const NOW = Date.parse('2026-10-03T10:00:00.000Z')
const iso = (ms: number) => new Date(ms).toISOString()

type TestBody = Extract<Parameters<typeof test>[1], (...args: never[]) => unknown>
type Engine = Parameters<TestBody>[0]
type On = Parameters<TestBody>[1]
type Surface = 'terminal' | 'desktop'

const SURFACES: readonly Surface[] = ['terminal', 'desktop']

function stubEngine(on: On, beneath: typeof EMPTY_BAND | typeof THUMBNAILS = EMPTY_BAND) {
  mock.clock(on, { now: NOW })
  on('ui.render', () => beneath as never)
  on('session.measure', ($, e) => ({ changed: [...e.changed] }))
}

async function drawBand($: Engine, surface: Surface = 'terminal'): Promise<string> {
  const ui = await $.ui.mount({
    plugin: 'kc-status-bar',
    surface,
    component: 'AbovePrompt',
    props: {
      hasSurvey: false,
      isCollapsed: false,
      isWorking: false,
      maxRows: 20,
      bodyColumns: 200,
      scroll: { offset: 0, bodyRows: 20 },
      view: {},
    },
  })
  return JSON.stringify(await ui.drawn())
}

const makeMeasurement = (sevenDayPercent: number) => ({
  context: { window: 200_000, tokens: 20_000, percent: 11 },
  rateLimits: [{ kind: 'seven_day', percentUsed: sevenDayPercent }],
  changed: ['rateLimits' as const],
})

for (const surface of SURFACES) {
  test(`band draws only the model, the branch and the two limits on ${surface}`, async ($, on) => {
    stubEngine(on)
    on('session.model', () => ({ value: 'claude-opus-5-5' }))
    on('process.run', () => ({ value: BRANCH_RESULT }))
    on('prompt.submit', ($, e) => ({ text: e.text }))
    await $.session.measure({
      context: { window: 1_000_000, tokens: 162_400, percent: 16 },
      rateLimits: [
        { kind: 'five_hour', percentUsed: 20, resetsAt: iso(NOW + 2 * HOUR + 40 * 60_000) },
        { kind: 'seven_day', percentUsed: 58, resetsAt: iso(NOW + 31 * HOUR) },
      ],
      cost: { usd: 4.32 },
      changed: ['rateLimits', 'cost'],
    })
    // A prompt is one of the moments the band reads the branch.
    await $.prompt.submit({ text: 'hi', wait: false, origin: { kind: 'composer' } })

    const drawn = await drawBand($, surface)

    for (const shown of ['Opus 5.5', 'feat/usage-band', '5h ', '20%', '2h 40m', '7d ', '58%', '1d 7h']) {
      expect(drawn).toContain(shown)
    }
    for (const removed of ['ctx', '16%', '4.32', '↑', '↓']) {
      expect(drawn).not.toContain(removed)
    }
    expect(drawn.split('"type":"Svg"').length - 1).toBe(surface === 'desktop' ? 4 : 0)
    expect(drawn.indexOf('5h ')).toBeLessThan(drawn.indexOf('7d '))
  })

  test(`keeps what the engine draws beneath above the pills on ${surface}, and leaves other plugins their part`, async ($, on) => {
    stubEngine(on, THUMBNAILS)
    await $.session.measure(makeMeasurement(10))

    const drawn = await drawBand($, surface)
    // `next(e)` answers the engine's own node; each other plugin's part is drawn beside the band, not inside it.
    const engineAt = drawn.indexOf('"type":"engine"')

    expect(engineAt).toBeGreaterThanOrEqual(0)
    expect(engineAt).toBeLessThan(drawn.indexOf('7d '))
    expect(drawn).toContain('"flexWrap":"wrap"')
    expect(drawn).toContain('[Image #1]')
  })

  test(`adds no row before there is anything to show on ${surface}`, async ($, on) => {
    stubEngine(on)

    expect(await drawBand($, surface)).not.toContain('"flexWrap":"wrap"')
  })
}

test('draws no reset time for a limit that has none, and only its figure in bold', async ($, on) => {
  stubEngine(on)
  await $.session.measure(makeMeasurement(10))

  const drawn = await drawBand($)

  expect(drawn).not.toContain('↻')
  expect(drawn).toContain('"bold":false},"children":["7d "]')
})

// The figure shown decides its color, so 69.6 is drawn as an amber 70%.
for (const [percentUsed, shown, color] of [
  [10, '10%', '#2b2b2b'],
  [69.6, '70%', '#7a4a00'],
  [75, '75%', '#7a4a00'],
  [89.6, '90%', '#a3141c'],
  [92, '92%', '#a3141c'],
] as const) {
  test(`draws ${percentUsed}% of the 7-day limit as ${shown} in ${color}`, async ($, on) => {
    stubEngine(on)
    await $.session.measure(makeMeasurement(percentUsed))

    expect(await drawBand($)).toContain(`{"color":"${color}","bold":true},"children":["${shown}"]`)
  })
}
