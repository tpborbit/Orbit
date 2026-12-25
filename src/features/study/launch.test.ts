// Study with me after Orbit was closed: the same video at the same place, waiting for a tap on play.
import { beforeAll, describe, expect, it, vi } from 'vitest'

const kept = new Map<string, string>([
  ['orbit-focus', JSON.stringify({ state: { videoId: 'a', videoOpen: true, queue: ['a', 'b'] }, version: 1 })],
  ['orbit-video-times', JSON.stringify({ ytA: 90 })],
])
const local = { getItem: (k: string) => kept.get(k) ?? null, setItem: (k: string, v: string) => void kept.set(k, v), removeItem: (k: string) => void kept.delete(k) }
const sent: Array<{ yt: string; autoplay: boolean }> = []
vi.mock('../../native', () => ({
  OrbitNative: { studySet: async (o: { json: string }) => void sent.push(JSON.parse(o.json).study) },
  WEB_ORIGIN: 'https://orbit.example',
  isNativeApp: true,
  isIosApp: true,
}))
vi.mock('../../db/db', () => ({ db: { videos: { get: async (id: string) => ({ id, videoId: id === 'a' ? 'ytA' : 'ytB', title: id }) } } }))

let focus: typeof import('../../stores/focus')
let player: typeof import('./YouTubePlayer')
let native: typeof import('./NativeStudy')

beforeAll(async () => {
  vi.stubGlobal('localStorage', local)
  vi.stubGlobal('window', { localStorage: local })
  vi.stubGlobal('document', { documentElement: { classList: { contains: () => false } } })
  vi.stubGlobal('matchMedia', () => ({ matches: false }))
  vi.stubGlobal('getComputedStyle', () => ({ getPropertyValue: () => '' }))
  focus = await import('../../stores/focus')
  player = await import('./YouTubePlayer')
  native = await import('./NativeStudy')
})

describe('the video left open last time', () => {
  it('is there again, where it was, and the player is told to wait', async () => {
    await native.sendStudy()
    expect(sent.at(-1)).toMatchObject({ yt: 'ytA', autoplay: false })
    expect(player.videoTimes.get('ytA')).toBe(90)
  })

  it('plays when you choose it or go to the next one', async () => {
    const f = focus.useFocus.getState()
    f.openVideo('a', ['a', 'b'])
    await native.sendStudy()
    expect(sent.at(-1)).toMatchObject({ yt: 'ytA', autoplay: true })
    focus.useFocus.setState({ videoAuto: false })
    f.nextVideo()
    await native.sendStudy()
    expect(sent.at(-1)).toMatchObject({ yt: 'ytB', autoplay: true })
  })

  it('keeps each place on the device, and the waiting is not stored', () => {
    player.videoTimes.set('ytB', 12)
    player.videoTimes.delete('ytA')
    expect(JSON.parse(kept.get('orbit-video-times')!)).toEqual({ ytB: 12 })
    expect(JSON.parse(kept.get('orbit-focus')!).state).not.toHaveProperty('videoAuto')
  })
})
