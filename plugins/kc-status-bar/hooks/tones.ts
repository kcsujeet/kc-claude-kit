export type Tone = 'accent' | 'muted' | 'ink' | 'warning' | 'critical'
export type Segment = { text: string; tone: Tone }

// Dark amber and red rather than bright yellow and red, so the figure keeps at
// least 5.6:1 contrast on a light pill (WCAG AA asks 4.5:1).
export const LIGHT_COLORS: Record<Tone, string> = {
  accent: '#d97757',
  muted: '#5f6b66',
  ink: '#2b2b2b',
  warning: '#7a4a00',
  critical: '#a3141c',
}

export const DARK_COLORS: Record<Tone, string> = {
  accent: '#d97757',
  muted: '#9a9a9a',
  ink: '#e6e6e6',
  warning: '#e5a84b',
  critical: '#ff8a8a',
}

const WARNING_PERCENT = 70
const CRITICAL_PERCENT = 90

/** The tone of a usage figure: ink below 70%, a warning from 70%, critical from 90%. */
export function getUsageTone(percent: number): Tone {
  if (percent >= CRITICAL_PERCENT) return 'critical'
  if (percent >= WARNING_PERCENT) return 'warning'
  return 'ink'
}
