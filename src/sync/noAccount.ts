/* Samut without an account (the apps): everything stays on the device until you sign in. A new app opens this way,
 * straight into your notes; signing in is asked for only when you want your notes on another device. */
import { create } from 'zustand'
import { isNativeApp } from '../native'

const KEY = 'orbit-no-account'
/** (engine.ts) someone signed in here before: their sign-in running out must ask again, not turn into "no account" */
const LAST_USER = 'orbit-last-user'
export function startsWithoutAccount(native: boolean) {
  try {
    const v = localStorage.getItem(KEY)
    return v === null ? native && localStorage.getItem(LAST_USER) === null : v === '1'
  } catch {
    return false
  }
}
export const useNoAccount = create<{ on: boolean }>(() => ({ on: startsWithoutAccount(isNativeApp) }))

export function setNoAccount(on: boolean) {
  try {
    localStorage.setItem(KEY, on ? '1' : '0')
  } catch {
    /* ignore */
  }
  useNoAccount.setState({ on })
}
