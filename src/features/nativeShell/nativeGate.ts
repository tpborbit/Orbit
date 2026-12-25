import { OrbitNative, isIosApp } from '../../native'

/**
 * iPad: the start and sign-in screens are native (native/…/Shell/ShellGate.swift). The web app only says which
 * screen to show and does the work its buttons ask for. "none" once your page is up.
 */
export type GateKind = 'boot' | 'signin' | 'recovery' | 'waiting' | 'denied' | 'choose' | 'error' | 'none'
export interface GateState {
  kind: GateKind
  email?: string
  online?: boolean
  providers?: string[]
  msg?: { ok: boolean; text: string } | null
  busy?: boolean
  /** "Use Orbit without an account" is offered */
  canSkip?: boolean
  error?: string
  theme?: Record<string, unknown>
}

export const nativeGate = isIosApp

let last = ''
let themeOf: (() => Record<string, unknown>) | undefined

export function setGate(s: GateState) {
  if (!nativeGate) return
  // the look of your settings (once they're read)
  if (!s.theme && s.kind !== 'none') {
    if (themeOf) s = { ...s, theme: themeOf() }
    else void import('./nativeShell').then((m) => (themeOf = m.themeTokens))
  }
  const j = JSON.stringify(s)
  if (j === last) return
  last = j
  void OrbitNative.gate({ json: j }).catch(() => {})
}

export function gateHidden() {
  return last.includes('"kind":"none"')
}

export function onGateAction(fn: (a: { action: string; email?: string; password?: string }) => void) {
  if (!nativeGate) return () => {}
  const h = OrbitNative.addListener('gateAction', (d) => {
    try {
      fn(JSON.parse(d.json))
    } catch {
      /* ignore */
    }
  })
  return () => void h.then((x) => x.remove())
}
