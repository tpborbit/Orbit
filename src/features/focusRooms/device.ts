/* What the phone does for a running session: the screen stays on, and it says when the session ends even with Samut
 * closed (Android: an alarm and a notification, OrbitFocusAlarm.java). */
import { OrbitNative, isAndroidApp } from '../../native'

export async function askNotify(): Promise<boolean> {
  if (isAndroidApp) return (await OrbitNative.notifyPermission()).granted
  if (!('Notification' in window)) return false
  return Notification.permission === 'granted' || (await Notification.requestPermission()) === 'granted'
}

let lock: { release: () => Promise<void> } | null = null
let want = false
async function hold() {
  if (!want || lock || document.visibilityState !== 'visible') return
  try {
    const got = await (navigator as unknown as { wakeLock?: { request: (t: 'screen') => Promise<{ release: () => Promise<void>; addEventListener: (e: string, f: () => void) => void }> } }).wakeLock?.request('screen')
    if (!got) return
    lock = got
    got.addEventListener('release', () => (lock = null))
    if (!want) void got.release()
  } catch {
    /* battery saver refuses it */
  }
}
/** (the lock is given up when the page is left: taken again on coming back) */
export function keepAwake(on: boolean) {
  want = on
  if (isAndroidApp) void OrbitNative.keepAwake({ on }).catch(() => {})
  else if (on) void hold()
  else void lock?.release().catch(() => {})
}
if (typeof document !== 'undefined') document.addEventListener('visibilitychange', () => void hold())

let lastAlarm = ''
/** `at` 0: no alarm */
export function focusAlarm(o: { at: number; title: string; body: string; sound: boolean }) {
  if (!isAndroidApp) return
  // (the same end within a couple of seconds is the same session)
  const key = o.at ? `${Math.round(o.at / 2000)}|${o.title}|${o.sound}` : ''
  if (key === lastAlarm) return
  lastAlarm = key
  void OrbitNative.focusAlarm(o).catch(() => {})
}
