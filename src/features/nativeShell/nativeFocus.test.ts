// The focus rooms' buttons against the real timer: start, pause, end, break, one more, in every room the same.
import 'fake-indexeddb/auto'
import { beforeEach, describe, expect, it, vi } from 'vitest'

const kept = new Map<string, string>()
vi.stubGlobal('localStorage', { getItem: (k: string) => kept.get(k) ?? null, setItem: (k: string, v: string) => void kept.set(k, v), removeItem: (k: string) => void kept.delete(k) })
vi.stubGlobal('window', Object.assign(globalThis, { dispatchEvent: () => true, addEventListener: () => undefined }))

const { db } = await import('../../db/db')
const { getSettings } = await import('../../db/repo')
const { useFocus, UNLIMITED_MS } = await import('../../stores/focus')
const { nativeFocusAction: act } = await import('./nativeFocus')

const MIN = 60_000
const timer = () => useFocus.getState().timer
const rows = () => db.focusSessions.toArray()
/** as if the running session had begun this long ago */
const ago = (ms: number) => useFocus.setState((s) => ({ timer: { ...s.timer, startedAt: Date.now() - ms, segmentStartedAt: Date.now() - ms } }))
const settled = () => new Promise((r) => setTimeout(r, 60))

beforeEach(async () => {
  await db.focusSessions.clear()
  await db.tasks.clear()
  await act({ action: 'mode', mode: 'focus' })
  await act({ action: 'prefs', patch: { focusMin: 25, shortBreakMin: 5, sound: false, autoStartBreak: true } })
  await db.focusSessions.clear()
})

describe('native focus rooms', () => {
  it('starts, pauses, goes on and ends; under half a minute leaves no session', async () => {
    await act({ action: 'start', mode: 'focus' })
    expect(timer()).toMatchObject({ status: 'running', mode: 'focus', plannedMs: 25 * MIN })
    await act({ action: 'pause' })
    expect(timer().status).toBe('paused')
    await act({ action: 'resume' })
    await act({ action: 'reset' })
    expect(timer()).toMatchObject({ status: 'idle', mode: 'focus' })
    expect(await rows()).toHaveLength(0)
  })

  it('ending early keeps the time so far', async () => {
    await act({ action: 'start', mode: 'focus', note: 'read' })
    ago(3 * MIN)
    await act({ action: 'reset' })
    const [x] = await rows()
    expect(x).toMatchObject({ status: 'interrupted', note: 'read' })
    expect(Math.round(x.elapsedMs / MIN)).toBe(3)
  })

  it('a café session is the same length, with its cup in the log', async () => {
    await act({ action: 'prefs', patch: { focusMin: 50, shortBreakMin: 10 } })
    await act({ action: 'start', mode: 'focus', drink: 'matcha', name: 'Pon' })
    expect(timer().plannedMs).toBe(50 * MIN)
    ago(51 * MIN)
    useFocus.getState().tick(Date.now())
    await settled()
    const done = (await rows()).find((x) => x.mode === 'focus')
    expect(done).toMatchObject({ status: 'completed', cafe: { drink: 'matcha', size: 'grande' } })
    // the break came by itself; "One more" ends it and starts again
    expect(timer()).toMatchObject({ mode: 'short_break', status: 'running' })
    await act({ action: 'start', mode: 'focus' })
    expect(timer()).toMatchObject({ mode: 'focus', status: 'running' })
  })

  it('no limit counts on until it is finished, and counts as done', async () => {
    await act({ action: 'start', mode: 'focus', noLimit: true })
    expect(timer().plannedMs).toBe(UNLIMITED_MS)
    ago(7 * MIN)
    await act({ action: 'finish' })
    await settled()
    const x = (await rows()).find((r) => r.mode === 'focus')!
    expect(x.status).toBe('completed')
    expect(Math.round(x.elapsedMs / MIN)).toBe(7)
  })

  it('a break can be started and skipped', async () => {
    await act({ action: 'start', mode: 'break' })
    expect(timer()).toMatchObject({ mode: 'short_break', status: 'running', plannedMs: 5 * MIN })
    await act({ action: 'mode', mode: 'focus' })
    expect(timer()).toMatchObject({ mode: 'focus', status: 'idle' })
  })

  it('what you work on: a task or your own words; Nothing clears it', async () => {
    await db.tasks.add({ id: 't1', title: 'Chapter 4', status: 'todo', projectId: 'p1', createdAt: '', updatedAt: '' } as never)
    await act({ action: 'link', taskId: 't1' })
    expect(timer()).toMatchObject({ taskId: 't1', projectId: 'p1' })
    await act({ action: 'link', note: ' Read papers ' })
    expect(timer()).toMatchObject({ taskId: undefined, note: 'Read papers' })
    await act({ action: 'link', taskId: '' })
    expect(timer().note).toBeUndefined()
    expect(timer().projectId).toBeUndefined()
  })

  it('settings change one at a time and stay', async () => {
    await act({ action: 'prefs', patch: { keepAwake: false } })
    await act({ action: 'preset', preset: '50/10' })
    expect((await getSettings()).focus).toMatchObject({ keepAwake: false, preset: '50/10', focusMin: 50, shortBreakMin: 10 })
  })
})
