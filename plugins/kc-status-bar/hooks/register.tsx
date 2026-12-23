import { atom, read, update } from 'claude-code'
import type { EngineInterface, Register } from 'claude-code'

import type { Limit } from '../types'
import { formatModel, formatRemaining } from './format'
import { OUTLINE_PILL_HEIGHT, drawOutlinePill } from './outline-pill'
import { LIGHT_COLORS, getUsageTone } from './tones'
import type { Segment } from './tones'

const limitsAtom = atom({ plugin: 'kc-status-bar', key: 'limits' } as const, [] as readonly Limit[])
const nowAtom = atom({ plugin: 'kc-status-bar', key: 'now' } as const, 0)
const modelAtom = atom({ plugin: 'kc-status-bar', key: 'model' } as const, null as string | null)
const branchAtom = atom({ plugin: 'kc-status-bar', key: 'branch' } as const, null as string | null)

const PILL_PADDING_X = 2
// A blank row between pill rows once a narrow terminal wraps them.
const PILL_ROW_GAP = 1
const PILL_BACKGROUND = '#e8e8e8'

// The limits shown, in this order; any other kind is left out.
const SHOWN_LIMITS = [
  { kind: 'five_hour', label: '5h' },
  { kind: 'seven_day', label: '7d' },
] as const

type Pill = { key: string; segments: Segment[] }

// The band is cosmetic: a failed lookup keeps the model last shown rather than
// failing the hook that asked.
async function refreshModel($: EngineInterface): Promise<void> {
  try {
    const model = await $.session.model()
    await update($, modelAtom, () => model)
  } catch {
    return
  }
}

// Empty outside a repository and on a detached HEAD, both shown as no pill.
async function refreshBranch($: EngineInterface): Promise<void> {
  try {
    const { exitCode, stdout } = await $.process.run(['git', 'branch', '--show-current'])
    const branch = exitCode === 0 ? stdout.trim() : ''
    await update($, branchAtom, () => (branch === '' ? null : branch))
  } catch {
    return
  }
}

function buildLimitSegments(label: string, limit: Limit, now: number): Segment[] {
  const percent = Math.round(limit.percentUsed)
  const segments: Segment[] = [
    { text: `${label} `, tone: 'muted' },
    { text: `${percent}%`, tone: getUsageTone(percent) },
  ]
  const resetsAtMs = limit.resetsAt === undefined ? NaN : Date.parse(limit.resetsAt)
  if (Number.isNaN(resetsAtMs)) return segments
  return [...segments, { text: ` ↻ ${formatRemaining(resetsAtMs, now)}`, tone: 'muted' }]
}

export const register: Register = (on) => {
  on('session.start', async ($, e, next) => {
    const result = await next(e)
    const usage = await $.session.usage()
    await update($, limitsAtom, () => usage.rateLimits)
    const startedNow = await $.clock.now()
    await update($, nowAtom, () => startedNow)
    await refreshModel($)
    await refreshBranch($)
    $.clock.every(30_000, async () => {
      const tickNow = await $.clock.now()
      await update($, nowAtom, () => tickNow)
    })
    return result
  })

  on('session.measure', async ($, e, next) => {
    await update($, limitsAtom, () => e.rateLimits)
    const measuredNow = await $.clock.now()
    await update($, nowAtom, () => measuredNow)
    await refreshModel($)
    return next(e)
  })

  // A /model switch shows as soon as the next prompt goes out; a branch switched
  // outside the session, by then too.
  on('prompt.submit', async ($, e, next) => {
    const result = await next(e)
    await refreshModel($)
    await refreshBranch($)
    return result
  })

  // A checkout the model runs shows as soon as the command returns.
  on('tool.call', { tool: 'Bash' }, async ($, e, next) => {
    const result = await next(e)
    await refreshBranch($)
    return result
  })

  on('ui.render', { component: 'AbovePrompt' }, async ($, e, next) => {
    if (e.props.hasSurvey) return next(e)

    const limits = await read($, limitsAtom)
    await read($, nowAtom) // subscribes the band to the 30s tick
    const now = await $.clock.now()
    const model = await read($, modelAtom)
    const branch = await read($, branchAtom)

    const pills: Pill[] = []
    if (model !== null) {
      pills.push({ key: 'model', segments: [{ text: '✦ ', tone: 'accent' }, { text: formatModel(model), tone: 'ink' }] })
    }
    if (branch !== null) {
      pills.push({ key: 'branch', segments: [{ text: '⎇ ', tone: 'muted' }, { text: branch, tone: 'ink' }] })
    }
    for (const { kind, label } of SHOWN_LIMITS) {
      const limit = limits.find((candidate) => candidate.kind === kind)
      if (limit !== undefined) pills.push({ key: kind, segments: buildLimitSegments(label, limit, now) })
    }

    // The band is shared: whatever the plugins beneath drew stays, stacked above the
    // pills, so the pills never hide it and an empty band adds no rows.
    const above = await next(e)
    if (pills.length === 0) return above

    if (e.surface === 'desktop') {
      const { Box, Svg } = $.ui.resolve(e)
      return (
        <Box flexDirection="column">
          {above}
          <Box flexDirection="row" flexWrap="wrap" gap="xs">
            {pills.map(({ key, segments }) => (
              <Svg key={key} height={OUTLINE_PILL_HEIGHT} {...drawOutlinePill(segments)} />
            ))}
          </Box>
        </Box>
      )
    }

    const { Box, Text } = $.ui.resolve(e)
    // Held to the band's own width so the row wraps instead of pushing the
    // transcript and the band's [-] past the terminal's edge.
    const bandWidth = e.props.bodyColumns
    return (
      <Box flexDirection="column">
        {above}
        <Box flexDirection="row" flexWrap="wrap" rowGap={PILL_ROW_GAP} width={bandWidth} paddingX={1} paddingTop={1}>
          {pills.map(({ key, segments }) => (
            <Box key={key} backgroundColor={PILL_BACKGROUND} paddingX={PILL_PADDING_X} marginRight={1}>
              <Text backgroundColor={PILL_BACKGROUND}>
                {segments.map(({ text, tone }) => {
                  const isNameOrFigure = tone !== 'accent' && tone !== 'muted'
                  return (
                    <Text key={text} color={LIGHT_COLORS[tone]} bold={isNameOrFigure}>
                      {text}
                    </Text>
                  )
                })}
              </Text>
            </Box>
          ))}
        </Box>
      </Box>
    )
  })
}
