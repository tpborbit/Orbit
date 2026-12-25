/* Orbit without an account (the apps): everything stays on the device until you sign in. */
import { create } from 'zustand'

const KEY = 'orbit-no-account'
const saved = () => {
  try {
    return localStorage.getItem(KEY) === '1'
  } catch {
    return false
  }
}
export const useNoAccount = create<{ on: boolean }>(() => ({ on: saved() }))

export function setNoAccount(on: boolean) {
  try {
    if (on) localStorage.setItem(KEY, '1')
    else localStorage.removeItem(KEY)
  } catch {
    /* ignore */
  }
  useNoAccount.setState({ on })
}
