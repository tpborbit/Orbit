/* The rules of the focus rooms, the same as the iPad's and iPhone's (Shell/FocusRoom.swift, FocusOrder.swift,
 * ShellCafe.swift): where a session is, what can be ordered, stamps, gifts and days in a row. */
import { toDateKey } from '../../lib/util'
import { COOKIES } from './cookie'

export type Room = 'timer' | 'cookie' | 'cafe' | 'video'
export const ROOMS: { id: Room; name: string }[] = [
  { id: 'timer', name: 'Timer' },
  { id: 'cookie', name: 'Cookie oven' },
  { id: 'cafe', name: 'Café' },
  { id: 'video', name: 'Study with me' },
]

export type Phase = 'ready' | 'running' | 'paused' | 'finished' | 'onBreak' | 'breakPaused'
export const isBreakPhase = (p: Phase) => p === 'onBreak' || p === 'breakPaused'

export interface DoneSession {
  id: string
  endedAt: number
  elapsedMs: number
}
/** where the session is now; `seen`: the finish that was already answered */
export function phaseOf(o: { status: 'idle' | 'running' | 'paused'; mode: string; elapsed: number; lastDone?: DoneSession; seen: string; now: number }): Phase {
  if (o.mode === 'focus') return o.status === 'running' ? 'running' : o.status === 'paused' ? 'paused' : 'ready'
  const ago = o.lastDone ? o.now - o.lastDone.endedAt : Infinity
  const fresh = !!o.lastDone && o.lastDone.id !== o.seen
  if (o.status === 'idle') return fresh && ago < 45 * 60_000 ? 'finished' : 'ready'
  // the break began by itself: the finish shows first, for a moment
  if (o.status === 'running') return fresh && ago < 20_000 && o.elapsed < 20_000 ? 'finished' : 'onBreak'
  return 'breakPaused'
}

export const DRINKS = [
  { id: 'americano', name: 'Americano', note: 'Bold and simple', unlockAt: 0 },
  { id: 'latte', name: 'Latte', note: 'Smooth and milky', unlockAt: 0 },
  { id: 'cappuccino', name: 'Cappuccino', note: 'A foamy classic', unlockAt: 0 },
  { id: 'mocha', name: 'Mocha', note: 'Chocolatey', unlockAt: 0 },
  { id: 'matcha', name: 'Matcha', note: 'Calm and green', unlockAt: 0 },
  { id: 'blacktea', name: 'Black tea', note: 'Warm and clear', unlockAt: 0 },
  { id: 'thaitea', name: 'Thai tea', note: 'Sweet and orange', unlockAt: 0 },
  { id: 'cocoa', name: 'Cocoa', note: 'A warm hug', unlockAt: 4 },
  { id: 'bluepea', name: 'Blue pea lemonade', note: 'Blue turns purple', unlockAt: 8 },
  { id: 'strawberry', name: 'Strawberry milk', note: 'Pink and creamy', unlockAt: 13 },
  { id: 'lemontea', name: 'Iced lemon tea', note: 'Bright and cool', unlockAt: 18 },
]
export const SOUNDS = [
  { id: 'cafe' as const, name: 'Café' },
  { id: 'rain' as const, name: 'Rain' },
  { id: 'fire' as const, name: 'Fire' },
]
export const VOLUMES: [string, number][] = [['Quiet', 0.25], ['Medium', 0.6], ['Loud', 1]]
export const SIZES = [
  { name: 'Small', focus: 25, rest: 5 },
  { name: 'Regular', focus: 50, rest: 10 },
  { name: 'Large', focus: 75, rest: 15 },
]
export const SWEETNESS = ['No sugar', '25%', '50%', '100%']
export const TOPPINGS = ['Plain', 'Sprinkles']
export const RING_COLOURS: [string, number][] = [['Red', 0xe0554a], ['Orange', 0xe8893a], ['Green', 0x4c9f70], ['Blue', 0x3f7fd9], ['Purple', 0x8a6bd1], ['Pink', 0xdb6a93]]

export type OrderRoom = 'cafe' | 'cookie'
export const menuOf = (room: OrderRoom) => (room === 'cookie' ? COOKIES.map((k) => ({ ...k, note: '' })) : DRINKS)

export function orderWords(room: OrderRoom, id: string, sweet: number, topping: number) {
  const name = menuOf(room).find((x) => x.id === id)?.name ?? ''
  if (room === 'cookie') return topping === 0 ? name : `${name} with ${TOPPINGS[topping].toLowerCase()}`
  return sweet === 0 ? `${name}, no sugar` : `${name}, ${SWEETNESS[sweet]} sweet`
}

/** what the next stamp brings, in both rooms */
function gifts() {
  return [...menuOf('cafe'), ...menuOf('cookie')].filter((i) => i.unlockAt > 0).map((i) => ({ name: i.name, at: i.unlockAt })).sort((a, b) => a.at - b.at)
}
export function nextGift(stamps: number) {
  const g = gifts().find((x) => x.at > stamps)
  return g ? { name: g.name, more: g.at - stamps } : null
}
/** the stamp just earned put this on the menu */
export function newGift(stamps: number) {
  const l = gifts().filter((x) => x.at === stamps).map((x) => x.name)
  return l.length ? l.join(' and ') : null
}

/** days in a row with a finished session, today or up to yesterday */
export function streak(sessions: { mode: string; status: string; date: string }[], today = new Date()) {
  const days = new Set(sessions.filter((x) => x.mode === 'focus' && x.status === 'completed').map((x) => x.date))
  const day = new Date(today)
  if (!days.has(toDateKey(day))) day.setDate(day.getDate() - 1)
  let n = 0
  while (days.has(toDateKey(day))) {
    n++
    day.setDate(day.getDate() - 1)
  }
  return n
}

/** the iPad's short lengths: "25m", "1h 5m" (ShellDates.minutes) */
export function shortMinutes(ms: number) {
  const m = Math.floor(ms / 60000)
  return m >= 60 ? `${Math.floor(m / 60)}h ${m % 60}m` : `${m}m`
}
