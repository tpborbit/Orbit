/** Kept handwritings: save, delete, the default one, and the short summary the apps' lists show. */
import { db } from '../../db/db'
import { newId, nowIso } from '../../lib/util'
import { ENGLISH_KEYS, NUMBER_KEYS, THAI_KEYS } from './testHand'
import type { Glyph, Handwriting } from './types'

const DEFAULT_KEY = 'orbit-handwriting-default'

/** a handwriting from an app (its full glyphs), checked and stored; returns its id */
export async function saveHandwriting(h: Partial<Handwriting> & { glyphs: Record<string, Glyph[]> }): Promise<string> {
  const now = nowIso()
  const old = h.id ? await db.handwritings.get(h.id) : undefined
  const glyphs: Record<string, Glyph[]> = {}
  for (const [k, vs] of Object.entries(h.glyphs ?? {})) {
    if (!Array.isArray(vs)) continue
    const ok = vs
      .filter((g) => g && Array.isArray(g.strokes) && Number.isFinite(g.advance))
      .slice(0, 3)
      .map((g) => ({ advance: +g.advance, strokes: g.strokes.filter((s) => Array.isArray(s) && s.length >= 3).map((s) => s.map((n) => +(+n).toFixed(4))) }))
    if (ok.length) glyphs[k] = ok
  }
  const rec: Handwriting = {
    id: h.id || newId(),
    name: (h.name ?? old?.name ?? '').trim() || 'My handwriting',
    glyphs,
    ...(h.thickness !== undefined ? { thickness: h.thickness } : old?.thickness !== undefined ? { thickness: old.thickness } : {}),
    // what was learned from words stays when letters are written again
    ...Object.fromEntries((['letterGap', 'wordGap', 'markGap'] as const).flatMap((k) => (Number.isFinite(h[k] ?? old?.[k]) ? [[k, +(h[k] ?? old![k]!)]] : []))),
    createdAt: old?.createdAt ?? now,
    updatedAt: now,
  }
  await db.handwritings.put(rec)
  if (!defaultHandwritingId()) setDefaultHandwriting(rec.id)
  return rec.id
}

export async function deleteHandwriting(id: string) {
  // to the Recycle Bin (30 days, on every device), not gone for good
  const { trashHandwriting } = await import('../../db/trash')
  await trashHandwriting(id)
  if (defaultHandwritingId() === id) {
    const next = (await db.handwritings.orderBy('updatedAt').reverse().first())?.id ?? ''
    setDefaultHandwriting(next)
  }
}

/** kept in memory too, for when the browser keeps nothing (private mode) */
let memDefault = ''
export function defaultHandwritingId(): string {
  try {
    return localStorage.getItem(DEFAULT_KEY) ?? memDefault
  } catch {
    return memDefault
  }
}
export function setDefaultHandwriting(id: string) {
  memDefault = id
  try {
    if (id) localStorage.setItem(DEFAULT_KEY, id)
    else localStorage.removeItem(DEFAULT_KEY)
  } catch {
    /* private mode: only in memory */
  }
}

/** the handwriting to write with: the one asked for, else the default, else the newest */
export async function handwritingFor(id?: string): Promise<Handwriting | undefined> {
  return (id ? await db.handwritings.get(id) : undefined) ?? (await db.handwritings.get(defaultHandwritingId() || '-')) ?? (await db.handwritings.orderBy('updatedAt').reverse().first())
}

const count = (h: Handwriting, keys: string[]) => keys.filter((k) => h.glyphs[k]?.length).length

/** for the apps' lists (no strokes): name, progress per tab, which keys are written */
export function summary(h: Handwriting) {
  return {
    id: h.id,
    name: h.name,
    english: count(h, ENGLISH_KEYS),
    englishOf: ENGLISH_KEYS.length,
    thai: count(h, THAI_KEYS),
    thaiOf: THAI_KEYS.length,
    numbers: count(h, NUMBER_KEYS),
    numbersOf: NUMBER_KEYS.length,
    keys: Object.keys(h.glyphs).filter((k) => h.glyphs[k]?.length),
    learned: h.letterGap !== undefined || h.wordGap !== undefined || h.markGap !== undefined,
    isDefault: defaultHandwritingId() === h.id,
    updatedAt: h.updatedAt,
  }
}

/** self-tests (simulator / emulator): the synthetic handwriting saved as "Test hand" when there is none; its id */
export async function ensureTestHandwriting(): Promise<string> {
  const have = await db.handwritings.get('test-hand')
  if (have) return have.id
  const { testHandwriting } = await import('./testHand')
  return saveHandwriting(testHandwriting())
}
