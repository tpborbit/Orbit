/* Built-in sticker packs: original artwork drawn in code (SVG), plus emoji.
   Inserted stickers are rasterised to PNG so they look the same everywhere and export cleanly. */

export interface BuiltInSticker {
  id: string
  name: string
  /** SVG markup, or an emoji character */
  svg?: string
  emoji?: string
  w: number
  h: number
}
export interface StickerPack {
  id: string
  name: string
  items: BuiltInSticker[]
}

const INK = '#2b2b30'
const svg = (w: number, h: number, body: string) => `<svg xmlns="http://www.w3.org/2000/svg" width="${w}" height="${h}" viewBox="0 0 ${w} ${h}">${body}</svg>`
const FONT = `font-family="-apple-system, 'SF Pro Rounded', 'Helvetica Neue', Arial, sans-serif"`

/* ------------------------------ Labels ------------------------------ */
const LABELS: Array<[string, string, string]> = [
  ['TO DO', '#ffd6a5', '#c4651a'],
  ['DONE', '#caffbf', '#2f8a3a'],
  ['IMPORTANT', '#ffadad', '#b3261e'],
  ['EXAM', '#a0c4ff', '#1f4fa8'],
  ['DEADLINE', '#ff8fab', '#a3123f'],
  ['REVIEW', '#bdb2ff', '#4b3aa8'],
  ['HOMEWORK', '#9bf6ff', '#0b6b78'],
  ['NOTE', '#fdffb6', '#7a6a00'],
  ['QUIZ', '#ffc6ff', '#8a2a8a'],
  ['LECTURE', '#d0f4de', '#2e6b4a'],
  ['READ', '#e4c1f9', '#5c2c86'],
  ['PRIORITY', '#ffe066', '#8a5a00'],
]
const label = ([text, bg, fg]: [string, string, string]): BuiltInSticker => {
  // text is forced to a fixed width (textLength) so long words never overflow the pill or hit the dot
  const tw = text.length * 17
  const w = 46 + tw + 24
  return {
    id: `label-${text.toLowerCase().replace(/\s/g, '-')}`,
    name: text,
    w,
    h: 64,
    svg: svg(
      w,
      64,
      `<rect x="3" y="5" width="${w - 6}" height="54" rx="27" fill="${bg}" stroke="${fg}" stroke-width="3"/>` +
        `<circle cx="27" cy="32" r="7" fill="${fg}"/>` +
        `<text x="46" y="41" textLength="${tw}" lengthAdjust="spacingAndGlyphs" font-size="24" font-weight="800" fill="${fg}" ${FONT}>${text}</text>`,
    ),
  }
}

/* ---------------------------- Washi tape ---------------------------- */
const torn = (w: number, h: number) => {
  // zig-zag ends like torn tape
  let l = `M14 0 `
  for (let y = 0; y <= h; y += 8) l += `L${y % 16 ? 6 : 14} ${y} `
  let r = ''
  for (let y = h; y >= 0; y -= 8) r += `L${y % 16 ? w - 6 : w - 14} ${y} `
  return `${l}L${w - 14} ${h} ${r}Z`
}
const tape = (id: string, name: string, base: string, pattern: string): BuiltInSticker => {
  const w = 320
  const h = 56
  return {
    id: `tape-${id}`,
    name,
    w,
    h,
    svg: svg(
      w,
      h,
      `<defs><clipPath id="c"><path d="${torn(w, h)}"/></clipPath><pattern id="p" width="24" height="24" patternUnits="userSpaceOnUse">${pattern}</pattern></defs>` +
        `<g clip-path="url(#c)" opacity="0.88"><rect width="${w}" height="${h}" fill="${base}"/><rect width="${w}" height="${h}" fill="url(#p)"/></g>`,
    ),
  }
}
const TAPES = [
  tape('stripes', 'Pink stripes', '#ffd1dc', '<rect width="12" height="24" fill="#ff9ebb"/>'),
  tape('dots', 'Mint dots', '#c8f2e1', '<circle cx="6" cy="6" r="3.2" fill="#55c49a"/><circle cx="18" cy="18" r="3.2" fill="#55c49a"/>'),
  tape('grid', 'Blue grid', '#d6e6ff', '<path d="M0 0H24M0 0V24" stroke="#7aa7ec" stroke-width="2"/>'),
  tape('check', 'Lemon check', '#fff6b8', '<rect width="12" height="12" fill="#ffe066"/><rect x="12" y="12" width="12" height="12" fill="#ffe066"/>'),
  tape('hearts', 'Lilac hearts', '#eadcff', '<path d="M12 18 C4 12 6 5 12 9 C18 5 20 12 12 18Z" fill="#b48ef0"/>'),
  tape('kraft', 'Kraft', '#d8b48a', '<path d="M0 24 L24 0" stroke="#c49a6c" stroke-width="2"/>'),
]

/* -------------------------- Arrows & marks -------------------------- */
const mark = (id: string, name: string, w: number, h: number, body: string): BuiltInSticker => ({ id: `mark-${id}`, name, w, h, svg: svg(w, h, body) })
const S = `stroke="${INK}" stroke-width="7" stroke-linecap="round" stroke-linejoin="round" fill="none"`
const MARKS = [
  mark('curve', 'Curved arrow', 200, 140, `<path d="M20 110 C60 20 140 20 170 70" ${S}/><path d="M146 66 L172 74 L176 46" ${S}/>`),
  mark('straight', 'Arrow', 220, 80, `<path d="M16 40 H196" ${S}/><path d="M168 16 L198 40 L168 64" ${S}/>`),
  mark('double', 'Double arrow', 220, 80, `<path d="M30 40 H190" ${S}/><path d="M56 16 L26 40 L56 64 M164 16 L194 40 L164 64" ${S}/>`),
  mark('loop', 'Loop arrow', 200, 150, `<path d="M20 120 C60 120 70 30 110 40 C150 50 120 110 90 90 C70 75 120 40 180 50" ${S}/><path d="M156 34 L182 50 L160 70" ${S}/>`),
  mark('star', 'Star', 130, 130, `<path d="M65 10 L80 48 L121 50 L89 75 L100 115 L65 92 L30 115 L41 75 L9 50 L50 48 Z" fill="#ffd60a" stroke="${INK}" stroke-width="5" stroke-linejoin="round"/>`),
  mark('sparkle', 'Sparkles', 140, 140, `<path d="M60 10 Q66 54 110 60 Q66 66 60 110 Q54 66 10 60 Q54 54 60 10Z" fill="#ffd60a" stroke="${INK}" stroke-width="4"/><path d="M112 88 Q114 108 130 110 Q114 112 112 130 Q110 112 94 110 Q110 108 112 88Z" fill="#ff9ebb" stroke="${INK}" stroke-width="3"/>`),
  mark('circle', 'Circle it', 220, 120, `<path d="M40 70 C30 20 180 10 200 50 C215 90 90 120 40 90 C20 76 40 40 110 30" stroke="#ff3b30" stroke-width="6" stroke-linecap="round" fill="none"/>`),
  mark('underline', 'Underline swoosh', 260, 50, `<path d="M10 34 C80 14 160 14 250 26" stroke="#0a84ff" stroke-width="9" stroke-linecap="round" fill="none"/>`),
  mark('check', 'Check', 120, 110, `<circle cx="60" cy="55" r="48" fill="#34c759"/><path d="M36 56 L54 74 L86 38" stroke="#fff" stroke-width="10" stroke-linecap="round" stroke-linejoin="round" fill="none"/>`),
  mark('cross', 'Cross', 110, 110, `<circle cx="55" cy="55" r="48" fill="#ff3b30"/><path d="M36 36 L74 74 M74 36 L36 74" stroke="#fff" stroke-width="10" stroke-linecap="round"/>`),
  mark('burst', 'Attention', 140, 140, `<path d="M70 6 L84 40 L120 26 L104 60 L136 76 L100 88 L110 124 L76 104 L56 134 L48 98 L10 102 L32 72 L6 46 L44 42 Z" fill="#ffcc00" stroke="${INK}" stroke-width="4" stroke-linejoin="round"/><text x="72" y="88" text-anchor="middle" font-size="54" font-weight="900" fill="${INK}" ${FONT}>!</text>`),
  mark('question', 'Question', 140, 120, `<path d="M20 20 H120 Q130 20 130 30 V78 Q130 88 120 88 H62 L38 110 L42 88 H20 Q10 88 10 78 V30 Q10 20 20 20Z" fill="#a0c4ff" stroke="${INK}" stroke-width="5" stroke-linejoin="round"/><text x="70" y="72" text-anchor="middle" font-size="48" font-weight="900" fill="${INK}" ${FONT}>?</text>`),
]

/* ---------------------------- Study icons ---------------------------- */
const ic = (id: string, name: string, body: string): BuiltInSticker => ({ id: `icon-${id}`, name, w: 128, h: 128, svg: svg(128, 128, body) })
const O = `stroke="${INK}" stroke-width="5" stroke-linejoin="round" stroke-linecap="round"`
const ICONS = [
  ic('book', 'Book', `<path d="M14 30 Q40 20 64 32 Q88 20 114 30 V104 Q88 94 64 106 Q40 94 14 104 Z" fill="#a0c4ff" ${O}/><path d="M64 32 V106" ${O}/>`),
  ic('pencil', 'Pencil', `<g transform="rotate(-40 64 64)"><rect x="22" y="52" width="72" height="24" rx="3" fill="#ffd60a" ${O}/><path d="M94 52 L118 64 L94 76 Z" fill="#f5d0a9" ${O}/><path d="M110 60 L118 64 L110 68Z" fill="${INK}"/><rect x="10" y="52" width="14" height="24" rx="4" fill="#ff8fab" ${O}/></g>`),
  ic('laptop', 'Laptop', `<rect x="24" y="28" width="80" height="54" rx="6" fill="#d6e6ff" ${O}/><path d="M12 92 H116 L108 104 H20 Z" fill="#bfc6d4" ${O}/>`),
  ic('coffee', 'Coffee', `<path d="M24 46 H92 V86 Q92 108 70 108 H46 Q24 108 24 86 Z" fill="#fff" ${O}/><path d="M92 56 Q112 56 112 72 Q112 88 92 88" fill="none" ${O}/><path d="M30 52 H86 V60 H30Z" fill="#8a5a3c"/><path d="M48 18 Q42 28 48 36 M64 14 Q58 26 64 36" fill="none" ${O}/>`),
  ic('clock', 'Alarm clock', `<circle cx="64" cy="70" r="40" fill="#ffadad" ${O}/><circle cx="64" cy="70" r="30" fill="#fff" ${O}/><path d="M64 52 V70 L76 78" fill="none" ${O}/><path d="M28 32 L40 22 M100 32 L88 22" ${O}/>`),
  ic('calendar', 'Calendar', `<rect x="18" y="26" width="92" height="84" rx="10" fill="#fff" ${O}/><path d="M18 50 H110" ${O}/><rect x="18" y="26" width="92" height="24" rx="10" fill="#ff8fab" ${O}/><path d="M42 16 V34 M86 16 V34" ${O}/><circle cx="44" cy="72" r="5" fill="${INK}"/><circle cx="64" cy="72" r="5" fill="${INK}"/><circle cx="84" cy="72" r="5" fill="#ff3b30"/><circle cx="44" cy="92" r="5" fill="${INK}"/>`),
  ic('bulb', 'Idea', `<path d="M64 14 Q100 14 100 52 Q100 72 82 84 V96 H46 V84 Q28 72 28 52 Q28 14 64 14Z" fill="#ffe066" ${O}/><path d="M48 106 H80 M52 116 H76" ${O}/><path d="M56 62 L64 74 L72 62" fill="none" ${O}/>`),
  ic('cap', 'Graduation', `<path d="M10 52 L64 28 L118 52 L64 76 Z" fill="#5e5ce6" ${O}/><path d="M32 62 V88 Q64 106 96 88 V62" fill="#7d7bf0" ${O}/><path d="M112 54 V86" ${O}/><circle cx="112" cy="90" r="6" fill="#ffd60a" ${O}/>`),
  ic('flask', 'Science', `<path d="M48 14 H80 M54 14 V52 L24 104 Q20 114 32 114 H96 Q108 114 104 104 L74 52 V14" fill="#c8f2e1" ${O}/><path d="M34 88 H94 L104 104 Q108 114 96 114 H32 Q20 114 24 104 Z" fill="#55c49a"/><circle cx="58" cy="96" r="4" fill="#fff"/><circle cx="74" cy="102" r="3" fill="#fff"/>`),
  ic('calc', 'Calculator', `<rect x="28" y="12" width="72" height="104" rx="10" fill="#bdb2ff" ${O}/><rect x="38" y="22" width="52" height="22" rx="4" fill="#fff" ${O}/>${[0, 1, 2].flatMap((r) => [0, 1, 2].map((c) => `<rect x="${38 + c * 18}" y="${54 + r * 18}" width="14" height="14" rx="3" fill="#fff" stroke="${INK}" stroke-width="3"/>`)).join('')}`),
  ic('heart', 'Heart', `<path d="M64 108 C24 80 10 56 22 36 C34 18 56 20 64 38 C72 20 94 18 106 36 C118 56 104 80 64 108Z" fill="#ff6b8b" ${O}/>`),
  ic('pin', 'Pin', `<path d="M64 112 V74" ${O}/><circle cx="64" cy="46" r="30" fill="#ff3b30" ${O}/><circle cx="54" cy="38" r="8" fill="#fff" opacity="0.7"/>`),
]

/* ------------------------------- Emoji ------------------------------- */
const EMOJI = '📌 ⭐ ✅ ❗ ❓ 💡 📚 ✏️ 📝 🎯 ⏰ 📅 🔥 💪 🎉 😊 😴 🤔 🙌 👍 💯 ❤️ 🌟 ☕ 🍀 🌈 🧠 🏆 📖 🖊️ 🧪 🧮 🩺 💊 🦴 🫀 🧬 🌍 💰 📈'.split(' ')

export const PACKS: StickerPack[] = [
  { id: 'labels', name: 'Labels', items: LABELS.map(label) },
  { id: 'tape', name: 'Washi tape', items: TAPES },
  { id: 'marks', name: 'Arrows & marks', items: MARKS },
  { id: 'icons', name: 'Study icons', items: ICONS },
  { id: 'emoji', name: 'Emoji', items: EMOJI.map((e, i) => ({ id: `emoji-${i}`, name: e, emoji: e, w: 128, h: 128 })) },
]

export const svgDataUrl = (s: string) => `data:image/svg+xml;charset=utf-8,${encodeURIComponent(s)}`

/** Rasterise a built-in sticker to a PNG blob (2× for crispness). */
export async function stickerPng(st: BuiltInSticker): Promise<Blob> {
  const k = 2
  const c = document.createElement('canvas')
  c.width = st.w * k
  c.height = st.h * k
  const ctx = c.getContext('2d')!
  if (st.emoji) {
    ctx.textAlign = 'center'
    ctx.textBaseline = 'middle'
    ctx.font = `${Math.round(st.h * k * 0.8)}px "Apple Color Emoji", "Segoe UI Emoji", "Noto Color Emoji", sans-serif`
    ctx.fillText(st.emoji, (st.w * k) / 2, (st.h * k) / 2 + st.h * k * 0.04)
  } else if (st.svg) {
    const img = new Image()
    img.src = svgDataUrl(st.svg)
    await img.decode()
    ctx.drawImage(img, 0, 0, c.width, c.height)
  }
  return new Promise((res, rej) => c.toBlob((b) => (b ? res(b) : rej(new Error('sticker'))), 'image/png'))
}
