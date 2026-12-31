/* What this device remembers for the focus rooms (the iPad keeps the same names in its own settings). */
import { create } from 'zustand'
import type { Room } from './logic'

const get = (k: string) => {
  try {
    return localStorage.getItem(k)
  } catch {
    return null
  }
}
const put = (k: string, v: string) => {
  try {
    localStorage.setItem(k, v)
  } catch {
    /* private mode */
  }
}
const num = (k: string, or: number) => {
  const v = get(k)
  return v === null || Number.isNaN(Number(v)) ? or : Number(v)
}

export interface RoomPrefs {
  look: Room
  ring: string
  cookie: string
  drink: string
  name: string
  volume: number
  sweet: number
  topping: number
  orderNo: number
  ticketCafe: string
  ticketCookie: string
  full: boolean
  noLimit: boolean
  /** Study with me: the video, the playlist and the three switches */
  video: string
  playlist: string
  starts: boolean
  pauses: boolean
  onStage: boolean
}

const KEYS: Record<keyof RoomPrefs, string> = {
  look: 'orbit-focus-look', ring: 'orbit-focus-ring', cookie: 'orbit-cookie-kind', drink: 'orbit-cafe-drink', name: 'orbit-cafe-name', volume: 'orbit-cafe-volume',
  sweet: 'orbit-order-sweet', topping: 'orbit-order-topping', orderNo: 'orbit-order-number', ticketCafe: 'orbit-order-ticket-cafe', ticketCookie: 'orbit-order-ticket-cookie',
  full: 'orbit-focus-full', noLimit: 'orbit-focus-nolimit', video: 'orbit-study-video', playlist: 'orbit-study-playlist', starts: 'orbit-study-with', pauses: 'orbit-study-breaks', onStage: 'orbit-study-stage',
}

function read(): RoomPrefs {
  const s = (k: keyof RoomPrefs, or: string) => get(KEYS[k]) ?? or
  const b = (k: keyof RoomPrefs, or: boolean) => (get(KEYS[k]) === null ? or : get(KEYS[k]) === '1')
  const look = get(KEYS.look)
  return {
    look: look === 'timer' || look === 'cookie' || look === 'cafe' || look === 'video' ? look : get('orbit-focus-tab') === 'cafe' ? 'cafe' : 'timer',
    ring: s('ring', ''),
    cookie: s('cookie', 'chip'),
    drink: s('drink', 'latte'),
    name: s('name', ''),
    volume: num(KEYS.volume, 0.6),
    sweet: Math.min(3, num(KEYS.sweet, 2)),
    topping: Math.min(1, num(KEYS.topping, 0)),
    orderNo: num(KEYS.orderNo, 0),
    ticketCafe: s('ticketCafe', ''),
    ticketCookie: s('ticketCookie', ''),
    full: b('full', true),
    noLimit: b('noLimit', false),
    video: s('video', ''),
    playlist: s('playlist', ''),
    starts: b('starts', true),
    pauses: b('pauses', true),
    onStage: b('onStage', true),
  }
}

export const useRoomPrefs = create<RoomPrefs>(() => read())
export function setRoom(patch: Partial<RoomPrefs>) {
  for (const [k, v] of Object.entries(patch)) put(KEYS[k as keyof RoomPrefs], typeof v === 'boolean' ? (v ? '1' : '0') : String(v))
  useRoomPrefs.setState(patch)
}

/* ---- the cookies baked, and stamps ---- */

const BAKED = 'orbit-cookie-baked'
export function baked(): Record<string, string> {
  try {
    return (JSON.parse(get(BAKED) ?? '{}') as Record<string, string>) ?? {}
  } catch {
    return {}
  }
}
/** each focus session that ended today keeps the cookie that was in the oven */
export function keepCookies(sessions: { id: string; mode: string; date: string }[], today: string) {
  const all = baked()
  let changed = false
  for (const x of sessions) {
    if (x.mode !== 'focus' || x.date !== today || all[x.id]) continue
    all[x.id] = useRoomPrefs.getState().cookie
    changed = true
  }
  if (changed) put(BAKED, JSON.stringify(all))
}
/** how many stamps you have (kinds stay unlocked once they are) */
export function stampsOf(sessions: { mode: string; status: string }[]) {
  const n = sessions.filter((x) => x.mode === 'focus' && x.status === 'completed').length
  const most = Math.max(n, num('orbit-cookie-total', 0))
  if (most !== num('orbit-cookie-total', 0)) put('orbit-cookie-total', String(most))
  return most
}
