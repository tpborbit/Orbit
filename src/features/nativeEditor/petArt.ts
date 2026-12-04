/* Desk pets for the iPad's native editor: the web's own pet drawings (PetArt.tsx) turned into picture
 * frames, with the legs / tail / wings posed the way index.css animates them (pet-step, pet-wag, pet-dangle,
 * pet-flap, pet-flipper, pet-shuffle). The iPad plays the frames and does the walking, hopping and bubbles. */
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

/** the parts' CSS transforms at phase v (0 → 1 → 0 over a cycle), per animation set */
function pose(species: string, set: string, v: number): Record<string, { t: string; o: string }> {
  const out: Record<string, { t: string; o: string }> = {}
  const tailFast = species === 'dog' && set !== 'idle' && set !== 'sleep'
  out['pet-tail'] = { t: `rotate(${(-10 + 22 * (tailFast ? (v * 2) % 1 : v)).toFixed(1)}deg)`, o: '100% 100%' }
  if (set === 'walk') {
    if (species === 'penguin') {
      out['pet-leg-a'] = { t: `translateY(${(-3 * v).toFixed(2)}px)`, o: '50% 0%' }
      out['pet-leg-b'] = { t: `translateY(${(-3 * (1 - v)).toFixed(2)}px)`, o: '50% 0%' }
    } else {
      out['pet-leg-a'] = { t: `rotate(${(-16 + 32 * v).toFixed(1)}deg)`, o: '50% 0%' }
      out['pet-leg-b'] = { t: `rotate(${(16 - 32 * v).toFixed(1)}deg)`, o: '50% 0%' }
    }
  }
  if (set === 'held') {
    out['pet-leg-a'] = { t: `rotate(${(-24 + 48 * v).toFixed(1)}deg)`, o: '50% 0%' }
    out['pet-leg-b'] = { t: `rotate(${(24 - 48 * v).toFixed(1)}deg)`, o: '50% 0%' }
  }
  if (set === 'held' || set === 'happy' || set === 'cheer') {
    if (species === 'goose') out['pet-wing'] = { t: `rotate(${(-4 - 24 * v).toFixed(1)}deg) scaleY(${(1 + 0.15 * v).toFixed(3)})`, o: '80% 50%' }
    if (species === 'penguin') out['pet-wing'] = { t: `rotate(${(32 * v).toFixed(1)}deg)`, o: '50% 10%' }
  }
  return out
}

async function frame(kind: string, face: Face, parts: Record<string, { t: string; o: string }>, w: number, h: number): Promise<string> {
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
    for (let i = 0; i < FRAMES; i++) {
      const v = (1 - Math.cos((2 * Math.PI * i) / FRAMES)) / 2
      list.push(await frame(kind, face, pose(b.species, set, v), w, h))
    }
    sets[set] = list
  }
  return { kind, species: b.species, label: b.label, speed: b.speed, w, h, sets }
}

/** one still picture of a pet (Settings' pet picker on iPad) */
export async function petThumb(kind: string) {
  const b = breedOf(kind)
  return frame(kind, 'happy', pose(b.species, 'walk', 0), Math.round(BASE_W * b.scale), Math.round(BASE_H * b.scale))
}

export const knownPet = (k: string) => BREEDS.some((b) => b.id === k)
