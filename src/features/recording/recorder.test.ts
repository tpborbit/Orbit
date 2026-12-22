// Stopping a recording always finishes, whatever the recorder does.
import 'fake-indexeddb/auto'
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { useRecorder } from './recorder'
import { getSettings, updateSettings } from '../../db/repo'

let mode: 'ok' | 'silent' | 'ended' = 'ok'
let allow: () => void = () => {}
class FakeRecorder {
  static isTypeSupported = () => true
  state = 'recording'
  mimeType = 'audio/mp4'
  onstop: (() => void) | null = null
  ondataavailable: ((e: { data: Blob }) => void) | null = null
  start() {
    this.ondataavailable?.({ data: new Blob(['sound']) })
    if (mode === 'ended') this.state = 'inactive'
  }
  stop() {
    if (this.state === 'inactive') throw new Error('InvalidStateError')
    this.state = 'inactive'
    if (mode === 'ok') setTimeout(() => this.onstop?.(), 5)
  }
}

describe('recorder', () => {
  const tracks = { stop: vi.fn() }
  beforeEach(() => {
    tracks.stop.mockClear()
    vi.stubGlobal('MediaRecorder', FakeRecorder)
    vi.stubGlobal('navigator', { mediaDevices: { getUserMedia: () => new Promise((res) => (allow = () => res({ getTracks: () => [tracks] }))) } })
  })
  afterEach(() => vi.unstubAllGlobals())
  const begin = async () => {
    const p = useRecorder.getState().start('d', 'Notes')
    allow()
    await p
    useRecorder.setState({ startedAt: Date.now() - 5000 })
  }

  it('Stop while the microphone is starting: it never begins', async () => {
    const p = useRecorder.getState().start('d', 'Notes')
    await useRecorder.getState().stop()
    allow()
    await p
    expect(useRecorder.getState().status).toBe('idle')
    expect(tracks.stop).toHaveBeenCalled()
  })
  it('two stops at once save one recording', async () => {
    mode = 'ok'
    await begin()
    const [a, b] = await Promise.all([useRecorder.getState().stop(), useRecorder.getState().stop()])
    expect(a?.id).toBeTruthy()
    expect(b?.id).toBe(a?.id)
  })
  it.each(['silent', 'ended'] as const)('a recorder that is %s still gives its sound back', async (m) => {
    mode = m
    await begin()
    const r = await useRecorder.getState().stop()
    expect(r?.ownerKey).toBe('d')
    expect(useRecorder.getState().status).toBe('idle')
  }, 10000)
})

describe('settings', () => {
  it('quick changes one after the other are all kept', async () => {
    await getSettings()
    await Promise.all([updateSettings({ inputMode: 'finger-draw' }), updateSettings({ inputMode: 'pencil-only' }), updateSettings({ reduceMotion: true } as never)])
    const s = await getSettings()
    expect(s.inputMode).toBe('pencil-only')
    expect((s as unknown as { reduceMotion: boolean }).reduceMotion).toBe(true)
  })
})
