import { DARK_COLORS, LIGHT_COLORS } from './tones'
import type { Segment, Tone } from './tones'

export const OUTLINE_PILL_HEIGHT = 22

const PADDING_X = 11
const FONT_SIZE = 12
// One character of the system monospaced font at FONT_SIZE. The text is centered, so
// an icon a little wider than that leaves both ends even.
const CHARACTER_WIDTH = 7.23
// Chinese, Japanese, Korean and emoji characters, about as wide as the font is high.
const WIDE_CHARACTER = /[\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}\p{Script=Hangul}\p{Emoji_Presentation}]/u
const TEXT_BASELINE = 15.2
// One grey that shows on a light page and on a dark one.
const OUTLINE_COLOR = '#808080'
const OUTLINE_OPACITY = 0.5

function buildToneRules(colors: Record<Tone, string>): string {
  return Object.entries(colors)
    .map(([tone, color]) => `.${tone} { fill: ${color} }`)
    .join(' ')
}

// The picture is drawn apart from the page, so it carries its own light and dark colors.
const STYLE = `
text { font: ${FONT_SIZE}px ui-monospace, Menlo, monospace }
.warning, .critical { font-weight: bold }
${buildToneRules(LIGHT_COLORS)}
@media (prefers-color-scheme: dark) { ${buildToneRules(DARK_COLORS)} }`

function measureText(text: string): number {
  return [...text].reduce(
    (total, character) => total + (WIDE_CHARACTER.test(character) ? FONT_SIZE : CHARACTER_WIDTH),
    0,
  )
}

// A branch name may hold & and <.
function escapeMarkup(text: string): string {
  return text.replaceAll('&', '&amp;').replaceAll('<', '&lt;')
}

/** A slim pill with a round outline, as an SVG: a Box can be neither this low nor this round. */
export function drawOutlinePill(segments: readonly Segment[]): { source: string; width: number; alt: string } {
  const alt = segments.map((segment) => segment.text).join('')
  const width = Math.ceil(measureText(alt)) + PADDING_X * 2
  const spans = segments.map(({ text, tone }) => `<tspan class="${tone}">${escapeMarkup(text)}</tspan>`).join('')
  const outlineHeight = OUTLINE_PILL_HEIGHT - 1
  const source = [
    `<svg xmlns="http://www.w3.org/2000/svg" width="${width}" height="${OUTLINE_PILL_HEIGHT}" viewBox="0 0 ${width} ${OUTLINE_PILL_HEIGHT}">`,
    `<style>${STYLE}</style>`,
    `<rect x="0.5" y="0.5" width="${width - 1}" height="${outlineHeight}" rx="${outlineHeight / 2}" fill="none" stroke="${OUTLINE_COLOR}" stroke-opacity="${OUTLINE_OPACITY}"/>`,
    `<text x="${width / 2}" y="${TEXT_BASELINE}" text-anchor="middle" xml:space="preserve">${spans}</text>`,
    '</svg>',
  ].join('')
  return { source, width, alt }
}
