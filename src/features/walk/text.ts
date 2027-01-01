/* The walkthrough's words, shared with the notebook tours in Java (one file for both). */
import { isAndroidApp } from '../../native'
import words from '../../../native/orbit-native/android/src/main/assets/samut-walk.json'

type Two = string[]
interface Words {
  ui: Record<string, Two>
  tours: Array<{ id: string; title: Two; line: Two; notebook?: boolean }>
  steps: Record<string, { title: Two; body: Two; phone?: Two; web?: Two }>
}
export const WORDS = words as unknown as Words

export const thai = () => typeof navigator !== 'undefined' && (navigator.language ?? '').toLowerCase().startsWith('th')
/** the website on a computer has no S Pen and is no tablet */
const onDesk = () => !isAndroidApp && window.matchMedia('(pointer: fine)').matches
export const onPhone = () => Math.min(window.innerWidth, window.innerHeight) < 600
const pick = (two: Two | undefined) => two?.[thai() ? 1 : 0] ?? ''
const fill = (s: string) => s.replaceAll('{device}', pick(WORDS.ui[onPhone() ? 'phone' : onDesk() ? 'computer' : 'tablet']))

export const ui = (key: string) => fill(pick(WORDS.ui[key]))
export const tourInfo = (id: string) => {
  const t = WORDS.tours.find((x) => x.id === id)
  return t ? { id, title: pick(t.title), line: pick(t.line), notebook: !!t.notebook } : undefined
}
export const stepWords = (id: string) => {
  const s = WORDS.steps[id]
  return { title: fill(pick(s?.title)), body: fill(pick(!isAndroidApp && s?.web ? s.web : onPhone() && s?.phone ? s.phone : s?.body)) }
}
