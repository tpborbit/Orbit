/* Desk pets for the iPad's native editor: the web's own pet drawings (PetArt.tsx) turned into picture
 * frames, with tail and wings posed the way index.css animates them (pet-wag, pet-flap, pet-flipper) and
 * legs that take real steps (legStep). The iPad plays the frames and does the walking, hopping and bubbles. */
import { loadSvg } from './svgImage'
import { createElement } from 'react'
import { BREEDS, PetSprite, breedOf, type Face } from '../pets/PetArt'

const BASE_W = 76
const BASE_H = 62
export const PET_SETS: Array<{ set: string; face: Face }> = [
  { set: 'walk', face: 'open' },
  { set: 'idle', face: 'open' },
  { set: 'sleep', face: 'sleep' },
  { set: 'held', face: 'held' },
  { set: 'happy', face: 'happy' },
  { set: 'cheer', face: 'determined' },
]
const FRAMES = 6
/** a stride needs more pictures than a wagging tail */
const STRIDE = 12

/** a step needs legs to see: how much higher the body and lower the legs stand than drawn (not while it lies asleep) */
const STAND: Record<string, [number, number]> = { goose: [0, 0], penguin: [2, 0], 'dog-maltese': [6, 3], 'dog-pom': [5, 4], 'cat-persian': [6, 3], 'dog-chihuahua': [1, 4] }
const standing = (kind: string) => STAND[kind] ?? [3, 3]

/** how one leg stands at `turn` of a stride (0…1): it swings forward in the air, then pushes back on the ground */
export function legStep(species: string, set: string, leg: 'a' | 'b', turn: number): { deg: number; x: number; y: number } {
  const t = 2 * Math.PI * (turn + (leg === 'a' ? 0 : 0.5))
  // (the pets face right; a leg turned the other way round, below its hip, is in front)
  if (set === 'walk') {
    const up = -4 * Math.max(0, Math.cos(t))
    return species === 'penguin' ? { deg: 0, x: 6 * Math.sin(t), y: up } : { deg: -26 * Math.sin(t), x: 0, y: up }
  }
  if (set === 'held') return species === 'penguin' ? { deg: 0, x: 3 * Math.sin(t), y: 2 } : { deg: -28 * Math.sin(t), x: 0, y: 2 }
  return { deg: 0, x: 0, y: 0 }
}

/** the parts' CSS transforms at phase v (0 → 1 → 0 over a cycle), per animation set */
function pose(species: string, set: string, v: number): Record<string, { t: string; o: string }> {
  const out: Record<string, { t: string; o: string }> = {}
  const tailFast = species === 'dog' && set !== 'idle' && set !== 'sleep'
  out['pet-tail'] = { t: `rotate(${(-10 + 22 * (tailFast ? (v * 2) % 1 : v)).toFixed(1)}deg)`, o: '100% 100%' }
  if (set === 'held' || set === 'happy' || set === 'cheer') {
    if (species === 'goose') out['pet-wing'] = { t: `rotate(${(-4 - 24 * v).toFixed(1)}deg) scaleY(${(1 + 0.15 * v).toFixed(3)})`, o: '80% 50%' }
    if (species === 'penguin') out['pet-wing'] = { t: `rotate(${(32 * v).toFixed(1)}deg)`, o: '50% 10%' }
  }
  return out
}

/** the hip: the middle of the leg's top (a rounded bar's, or where a drawn line starts) */
function hip(g: Element): [number, number] {
  const n = (el: Element, k: string) => Number(el.getAttribute(k) ?? 0)
  const bar = g.querySelector('rect')
  if (bar) return [n(bar, 'x') + n(bar, 'width') / 2, n(bar, 'y') + n(bar, 'width') / 2]
  const m = /^M(-?[\d.]+) (-?[\d.]+)/.exec(g.querySelector('path')?.getAttribute('d') ?? '')
  return m ? [Number(m[1]), Number(m[2])] : [0, 0]
}

/** legs and body as plain SVG transforms: they hold in every WebKit, also where a picture's own CSS doesn't */
export function standPet(doc: Document, kind: string, set: string, turn: number) {
  const { species } = breedOf(kind)
  const [up, down] = set === 'sleep' ? [0, 0] : standing(kind)
  for (const el of [...doc.documentElement.children]) {
    const leg = /pet-leg-([ab])/.exec(el.getAttribute('class') ?? '')
    if (leg) {
      const s = legStep(species, set, leg[1] as 'a' | 'b', turn)
      const [x, y] = hip(el)
      el.setAttribute('transform', `translate(${s.x.toFixed(2)} ${(s.y + down).toFixed(2)}) rotate(${s.deg.toFixed(1)} ${x} ${y})`)
    } else if (up) {
      const g = doc.createElementNS('http://www.w3.org/2000/svg', 'g')
      g.setAttribute('transform', `translate(0 ${-up})`)
      el.replaceWith(g)
      g.append(el)
    }
  }
}

async function frame(kind: string, face: Face, parts: Record<string, { t: string; o: string }>, w: number, h: number, set: string, turn: number): Promise<string> {
  const { renderToStaticMarkup } = await import('react-dom/server')
  // the SVG namespace has to be in the text before parsing: added afterwards, WebKit keeps every shape in no
  // namespace and draws nothing (the pets were invisible on iPad; the café art does the same)
  const markup = renderToStaticMarkup(createElement(PetSprite, { kind, face })).replace(/^<svg(?![^>]*xmlns=)/, '<svg xmlns="http://www.w3.org/2000/svg"')
  const doc = new DOMParser().parseFromString(markup, 'image/svg+xml')
  const svg = doc.documentElement
  svg.setAttribute('xmlns', 'http://www.w3.org/2000/svg')
  svg.setAttribute('width', String(w))
  svg.setAttribute('height', String(h))
  for (const [cls, p] of Object.entries(parts)) {
    doc.querySelectorAll(`.${cls}`).forEach((el) => el.setAttribute('style', `transform-box: fill-box; transform-origin: ${p.o}; transform: ${p.t};`))
  }
  standPet(doc, kind, set, turn)
  const img = await loadSvg(new XMLSerializer().serializeToString(doc))
  const cv = document.createElement('canvas')
  cv.width = w * 2
  cv.height = h * 2
  const ctx = cv.getContext('2d', { willReadFrequently: true })!
  // WebKit can hand over an SVG that draws as nothing yet (the pets were invisible on iPad): draw until
  // something is on the canvas
  for (let tries = 0; tries < 8; tries++) {
    ctx.clearRect(0, 0, cv.width, cv.height)
    ctx.drawImage(img, 0, 0, cv.width, cv.height)
    const px = ctx.getImageData(0, 0, cv.width, cv.height).data
    let seen = false
    for (let i = 3; i < px.length; i += 16) if (px[i] > 0) { seen = true; break }
    if (seen) break
    await new Promise((r) => setTimeout(r, 80))
  }
  return cv.toDataURL('image/png').split(',')[1] ?? ''
}

/** every frame of one pet: { walk: [png…], idle: […], … } plus its size and walking speed */
export async function petFrames(kind: string) {
  const b = breedOf(kind)
  const w = Math.round(BASE_W * b.scale)
  const h = Math.round(BASE_H * b.scale)
  const sets: Record<string, string[]> = {}
  for (const { set, face } of PET_SETS) {
    const list: string[] = []
    const many = set === 'walk' ? STRIDE : FRAMES
    for (let i = 0; i < many; i++) {
      const v = (1 - Math.cos((2 * Math.PI * i) / many)) / 2
      list.push(await frame(kind, face, pose(b.species, set, v), w, h, set, i / many))
    }
    sets[set] = list
  }
  return { kind, species: b.species, label: b.label, speed: b.speed, w, h, sets }
}

/** one still picture of a pet (Settings' pet picker on iPad) */
export async function petThumb(kind: string) {
  const b = breedOf(kind)
  return frame(kind, 'happy', pose(b.species, 'walk', 0), Math.round(BASE_W * b.scale), Math.round(BASE_H * b.scale), 'idle', 0)
}

export const knownPet = (k: string) => BREEDS.some((b) => b.id === k)
