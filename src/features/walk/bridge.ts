/* The walkthrough and the Android notebook editor, which draws its own card in Java over the page (Walk.java).
 * The web says what to run; the editor says what was done. */
import { db } from '../../db/db'
import type { OrbitDocument } from '../../db/types'
import { newId, nowIso } from '../../lib/util'
import { isAndroidApp } from '../../native'
import { mock, nativeEditorEnabled } from '../nativeEditor/flags'
import { isFresh, markOffered, markSeen, offered, seen, stopWalk, useWalk } from './store'
import { WORDS } from './text'
import { PAGE_TOURS } from './steps'

type Send = (payload: Record<string, unknown>) => void

/** notebook tours need the Android editor */
export const hasNotebookTours = () => (isAndroidApp || !!mock()) && nativeEditorEnabled()

/** a tour waiting for its notebook to open */
let pending: { tour: string; docId: string; back: string } | null = null

const hands = async () => (await db.handwritings.count()) > 0

/** the practice notebook (the one from before, or a new one) */
export async function practiceNotebook(): Promise<string> {
  const names = WORDS.ui.practice
  const old = await db.documents.filter((d) => names.includes(d.title)).first()
  if (old) return old.id
  const now = nowIso()
  const doc: OrbitDocument = {
    id: newId(),
    title: names[(navigator.language ?? '').startsWith('th') ? 1 : 0],
    kind: 'notebook',
    pages: Array.from({ length: 3 }, () => ({ id: newId(), source: { kind: 'template', template: 'lined' }, width: 595.28, height: 841.89, rotation: 0 })),
    favorite: false,
    paper: 'white',
    isPlanner: false,
    createdAt: now,
    updatedAt: now,
  }
  await db.documents.add(doc)
  return doc.id
}

/** from the list in Settings: into the practice notebook, and start there */
export async function startNotebookTour(tour: string) {
  const id = await practiceNotebook()
  pending = { tour, docId: id, back: '' }
  location.hash = `#/doc/${id}`
}

/** the editor is on screen */
export async function walkEditorOpened(docId: string, send: Send) {
  if (!isAndroidApp && !mock()) return
  send({ walk: { fresh: isFresh(), offered: offered(), seen: seen() } })
  const { run, step } = useWalk.getState()
  if (run?.tour === 'main' && (step === 'create' || step === 'write')) {
    const ids = PAGE_TOURS.main().map((s) => s.id)
    send({ walk: { run: 'main', offset: ids.indexOf('write'), total: ids.length, back: '', hands: await hands() } })
  } else if (pending?.docId === docId) {
    const p = pending
    pending = null
    send({ walk: { run: p.tour, back: p.back, hands: await hands() } })
  }
}

/** what the editor's card reports */
export async function walkCommand(c: { event?: string; tour?: string; back?: string }, docId: string, send: Send) {
  const tour = c.tour ?? ''
  if (!tour) return
  if (c.event === 'offered') markOffered(tour)
  else if (c.event === 'start') send({ walk: { run: tour, back: '', hands: await hands() } })
  else if (c.event === 'practice') {
    const id = await practiceNotebook()
    if (id === docId) send({ walk: { run: tour, back: c.back ?? '', hands: await hands() } })
    else {
      pending = { tour, docId: id, back: c.back ?? '' }
      send({ walk: { goto: id } })
    }
  } else if (c.event === 'left') {
    markSeen(tour)
    if (tour === 'main') stopWalk()
  } else if (c.event === 'done' && tour !== 'main') markSeen(tour)
}
