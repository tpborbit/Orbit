/* What the walkthrough remembers, and what is running now (ShellWalk.swift: seen, offered, fresh). */
import { create } from 'zustand'

const SEEN = 'samut-walk-seen'
const OFFERED = 'samut-walk-offered'
const FRESH = 'samut-walk-new'

const list = (key: string): string[] => {
  try {
    const v = JSON.parse(localStorage.getItem(key) ?? '[]')
    return Array.isArray(v) ? v : []
  } catch {
    return []
  }
}
const put = (key: string, value: string) => {
  try {
    localStorage.setItem(key, value)
  } catch {
    /* private window */
  }
}
const add = (key: string, id: string) => put(key, JSON.stringify([...new Set([...list(key), id])].sort()))

export const seen = () => list(SEEN)
export const offered = () => list(OFFERED)
export const markSeen = (id: string) => add(SEEN, id)
export const markOffered = (id: string) => add(OFFERED, id)
/** someone who just started with Samut: only they are offered tours without asking */
export const isFresh = () => {
  try {
    return localStorage.getItem(FRESH) === '1'
  } catch {
    return false
  }
}
export const setFresh = () => put(FRESH, '1')

interface WalkState {
  /** the tour running now; `key` starts it again from the top */
  run: { tour: string; key: number } | null
  /** the step it is on (the native editor asks, to take over the main tour) */
  step: string
  /** the list of tours is open */
  listOpen: boolean
}
export const useWalk = create<WalkState>(() => ({ run: null, step: '', listOpen: false }))

export const startWalk = (tour: string) => useWalk.setState((s) => ({ run: { tour, key: (s.run?.key ?? 0) + 1 }, step: '', listOpen: false }))
export const stopWalk = () => useWalk.setState({ run: null, step: '' })
export const openWalkList = () => useWalk.setState({ listOpen: true })
