/* Locked notebooks on Android (the iPad: ShellLock.swift). The lock password is kept on this device only, as a
 * salted hash; the phone's own fingerprint / face / screen lock opens them too. Unlocked notebooks stay open until
 * Samut goes to the background. */
import { OrbitNative, isAndroidApp } from '../../native'
import { passwordDialog } from '../../components/glass/confirm'
import { toast } from '../../components/glass/toast'

const KEY = 'orbit-notebook-lock'
export const unlocked = new Set<string>()
if (typeof document !== 'undefined') document.addEventListener('visibilitychange', () => document.hidden && unlocked.clear())

const hex = (b: ArrayBuffer | Uint8Array) => [...new Uint8Array(b as ArrayBuffer)].map((x) => x.toString(16).padStart(2, '0')).join('')
const hash = async (password: string, salt: string) => hex(await crypto.subtle.digest('SHA-256', new TextEncoder().encode(salt + password)))

export const hasLockPassword = () => !!localStorage.getItem(KEY)
export async function setLockPassword(p: string) {
  const salt = hex(crypto.getRandomValues(new Uint8Array(16)))
  localStorage.setItem(KEY, `${salt}:${await hash(p, salt)}`)
}
export async function checkLockPassword(p: string) {
  const [salt, want] = (localStorage.getItem(KEY) ?? ':').split(':')
  return !!want && (await hash(p, salt)) === want
}

/** the phone's own unlock (fingerprint, face, PIN): false when cancelled or there is none */
async function deviceUnlock(title: string): Promise<boolean> {
  if (!isAndroidApp) return false
  return OrbitNative.deviceUnlock({ title }).then(
    (r) => !!r.ok,
    () => false,
  )
}

/** choose the lock password (twice); true once it's set */
export async function choosePassword(): Promise<boolean> {
  for (;;) {
    const a = await passwordDialog({ title: 'Choose a lock password', body: 'Locked notebooks open with this password, or your fingerprint or screen lock. It’s kept only on this device.', confirmLabel: 'Next' })
    if (a === null) return false
    if (a.length < 4) {
      toast('Use at least 4 characters', 'error')
      continue
    }
    const b = await passwordDialog({ title: 'Type it again', confirmLabel: 'Set' })
    if (b === null) return false
    if (a !== b) {
      toast('The two didn’t match', 'error')
      continue
    }
    await setLockPassword(a)
    return true
  }
}

/** open a locked notebook: fingerprint first, then the password */
export async function unlockNotebook(id: string, title: string): Promise<boolean> {
  if (unlocked.has(id)) return true
  const done = () => {
    unlocked.add(id)
    return true
  }
  if (await deviceUnlock(`Open “${title}”`)) return done()
  // no password here yet (locked on the iPad, say): choosing one needs the phone's own lock first
  if (!hasLockPassword()) {
    toast('Choose a lock password first: it was locked on another device')
    return (await choosePassword()) ? done() : false
  }
  for (;;) {
    const p = await passwordDialog({ title: `“${title}” is locked`, body: 'Enter your lock password', confirmLabel: 'Open' })
    if (p === null) return false
    if (await checkLockPassword(p)) return done()
    toast('Wrong password', 'error')
  }
}
