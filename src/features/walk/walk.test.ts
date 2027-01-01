/* The words for every web step, and what the web and the Android editor's card tell each other (Walk.java). */
import 'fake-indexeddb/auto'
import { beforeEach, describe, expect, it, vi } from 'vitest'

vi.mock('../../native', () => ({ isAndroidApp: true, isIosApp: false, OrbitNative: {} }))
const store = new Map<string, string>()
vi.stubGlobal('localStorage', { getItem: (k: string) => store.get(k) ?? null, setItem: (k: string, v: string) => store.set(k, v), removeItem: (k: string) => store.delete(k) })
vi.stubGlobal('location', { hash: '' })
vi.stubGlobal('window', { innerWidth: 400, innerHeight: 800, matchMedia: () => ({ matches: false }) })

const { db } = await import('../../db/db')
const { walkCommand, walkEditorOpened, startNotebookTour } = await import('./bridge')
const { PAGE_TOURS } = await import('./steps')
const { seen, offered, startWalk, useWalk } = await import('./store')
const { WORDS } = await import('./text')

const sent: Array<Record<string, any>> = []
const send = (p: Record<string, unknown>) => void sent.push(p.walk as Record<string, any>)

beforeEach(async () => {
  sent.length = 0
  store.clear()
  useWalk.setState({ run: null, step: '' })
  await db.documents.clear()
})

describe('walkthrough', () => {
  it('has English and Thai words for every tour and step', () => {
    for (const [tour, steps] of Object.entries(PAGE_TOURS)) {
      expect(WORDS.tours.map((t) => t.id)).toContain(tour)
      for (const s of steps()) for (const two of [WORDS.steps[s.id]?.title, WORDS.steps[s.id]?.body]) expect(two?.filter(Boolean), s.id).toHaveLength(2)
    }
  })

  it('hands the writing part of the main tour to the editor', async () => {
    startWalk('main')
    useWalk.setState({ step: 'create' })
    await walkEditorOpened('a', send)
    expect(sent[1]).toMatchObject({ run: 'main', offset: 4, total: PAGE_TOURS.main().length })
  })

  it('opens the practice notebook for a tour asked for in another one, and comes back', async () => {
    await walkCommand({ event: 'practice', tour: 'pens', back: 'mine' }, 'mine', send)
    const id = sent[0].goto
    expect((await db.documents.get(id))?.pages).toHaveLength(3)
    await walkEditorOpened(id, send)
    expect(sent[2]).toMatchObject({ run: 'pens', back: 'mine' })
    // the same notebook next time
    await startNotebookTour('tape')
    expect(location.hash).toBe(`#/doc/${id}`)
    await walkEditorOpened(id, send)
    expect(sent.at(-1)).toMatchObject({ run: 'tape', back: '' })
  })

  it('remembers what was offered, done and left', async () => {
    startWalk('main')
    await walkCommand({ event: 'offered', tour: 'pens' }, 'a', send)
    await walkCommand({ event: 'done', tour: 'tools' }, 'a', send)
    await walkCommand({ event: 'done', tour: 'main' }, 'a', send)
    expect(offered()).toEqual(['pens'])
    expect(seen()).toEqual(['tools'])
    expect(useWalk.getState().run).not.toBeNull()
    await walkCommand({ event: 'left', tour: 'main' }, 'a', send)
    expect(useWalk.getState().run).toBeNull()
  })
})
