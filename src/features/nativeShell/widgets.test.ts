import 'fake-indexeddb/auto'
import { beforeAll, beforeEach, describe, expect, it, vi } from 'vitest'

const kept = new Map<string, string>()
vi.stubGlobal('localStorage', { getItem: (k: string) => kept.get(k) ?? null, setItem: (k: string, v: string) => void kept.set(k, v), removeItem: (k: string) => void kept.delete(k) })

let run: typeof import('./widgets').runWidgetActions
let db: typeof import('../../db/db').db
let repo: typeof import('../../db/repo')
let focus: typeof import('../../stores/focus').useFocus
let place: typeof import('../../native').widgetPlace
let n = 0
const id = () => `a${n++}`
const MIN = 60_000

beforeAll(async () => {
  ;({ runWidgetActions: run } = await import('./widgets'))
  ;({ db } = await import('../../db/db'))
  repo = await import('../../db/repo')
  ;({ useFocus: focus } = await import('../../stores/focus'))
  ;({ widgetPlace: place } = await import('../../native'))
})
beforeEach(async () => {
  await focus.getState().setMode('focus')
  await db.focusSessions.clear()
})

describe('pressed on a widget', () => {
  it('a tick, at the moment it was pressed; handed over twice counts once', async () => {
    const t = await repo.createTask({ title: 'Read', dueDate: '2026-12-25' })
    const a = { id: id(), at: Date.now() + 5, kind: 'task', task: t.id, done: true }
    expect(await run([a])).toEqual([a.id])
    const x = await db.tasks.get(t.id)
    expect(x?.status).toBe('done')
    expect(x?.completedAt).toBe(new Date(a.at).toISOString())
    await repo.setTaskDone(t.id, false)
    expect(await run([a])).toEqual([a.id])
    expect((await db.tasks.get(t.id))?.status).not.toBe('done')
  })

  it('ticked and unticked again: open', async () => {
    const t = await repo.createTask({ title: 'Read', dueDate: '2026-12-25' })
    const at = Date.now() + 5
    await run([{ id: id(), at: at + 1, kind: 'task', task: t.id, done: false }, { id: id(), at, kind: 'task', task: t.id, done: true }])
    expect((await db.tasks.get(t.id))?.status).not.toBe('done')
  })

  it('changed in Samut after the press: that stays; a task that is gone is done with', async () => {
    const t = await repo.createTask({ title: 'Read' })
    expect(await run([{ id: id(), at: Date.now() - 1000, kind: 'task', task: t.id, done: true }])).toHaveLength(1)
    expect((await db.tasks.get(t.id))?.status).not.toBe('done')
    expect(await run([{ id: id(), at: Date.now(), kind: 'task', task: 'gone', done: true }])).toHaveLength(1)
  })

  it('a timer started ten minutes ago has fifteen left', async () => {
    const at = Date.now() - 10 * MIN
    await run([{ id: id(), at, kind: 'focus', what: 'start', minutes: 25 }])
    expect(focus.getState().timer).toMatchObject({ status: 'running', mode: 'focus', plannedMs: 25 * MIN, startedAt: at, segmentStartedAt: at })
  })

  it('started, paused and finished hours ago: one session of the time it ran', async () => {
    const at = Date.now() - 180 * MIN
    await run([
      { id: id(), at, kind: 'focus', what: 'start', minutes: 50 },
      { id: id(), at: at + 10 * MIN, kind: 'focus', what: 'pause' },
      { id: id(), at: at + 30 * MIN, kind: 'focus', what: 'resume' },
      { id: id(), at: at + 35 * MIN, kind: 'focus', what: 'finish' },
    ])
    const l = (await db.focusSessions.toArray()).filter((x) => x.mode === 'focus')
    expect(l).toHaveLength(1)
    expect(l[0]).toMatchObject({ status: 'completed', elapsedMs: 15 * MIN, startedAt: at })
    expect(focus.getState().timer).toMatchObject({ status: 'idle', mode: 'focus' })
  })

  it('paused after ten minutes, Samut opened an hour later: the clock waits for the widget', async () => {
    const { expectWidgets, widgetsDone } = await import('../../stores/widgetsFirst')
    const at = Date.now() - 70 * MIN
    // running when Orbit went away
    await run([{ id: id(), at: Date.now(), kind: 'focus', what: 'start', minutes: 25 }])
    focus.setState((s) => ({ timer: { ...s.timer, startedAt: at, segmentStartedAt: at } }))
    expectWidgets(5000)
    focus.getState().tick(Date.now())
    await new Promise((r) => setTimeout(r, 60))
    expect(focus.getState().timer.status).toBe('running')
    await run([{ id: id(), at: at + 10 * MIN, kind: 'focus', what: 'pause' }])
    widgetsDone()
    expect(focus.getState().timer).toMatchObject({ status: 'paused', mode: 'focus', accumulatedMs: 10 * MIN })
    expect(await db.focusSessions.count()).toBe(0)
  })

  it('one that ran out, then another: both are kept', async () => {
    const at = Date.now() - 120 * MIN
    await run([
      { id: id(), at, kind: 'focus', what: 'start', minutes: 25 },
      { id: id(), at: at + 60 * MIN, kind: 'focus', what: 'start', minutes: 50 },
    ])
    const l = (await db.focusSessions.toArray()).filter((x) => x.mode === 'focus').map((x) => x.elapsedMs / MIN)
    expect(l.sort()).toEqual([25, 50])
  })
})

it('reads a widget’s address, and nothing else', () => {
  expect(place('com.ponpaul.orbit://open/today')).toEqual({ place: 'today', id: '' })
  expect(place('com.ponpaul.orbit://open/doc?id=ab%2F1')).toEqual({ place: 'doc', id: 'ab/1' })
  expect(place('com.ponpaul.orbit://auth?code=1')).toBeNull()
  expect(place('https://open/today')).toBeNull()
})
