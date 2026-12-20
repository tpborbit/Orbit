// The native editor's switches, kept apart from the editor itself (nativeEditor.ts), so the screens that only
// ask "is it on?" don't load the editor, the canvas library and PDF export while Orbit starts.
import { isAndroidApp, isIosApp } from '../../native'
import type { OrbitDocument } from '../../db/types'
import type { NativeEditorMock } from './nativeEditor'

const KEY = 'orbit-native-editor'

export const mock = (): NativeEditorMock | null => (import.meta.env.DEV ? ((window as unknown as { __orbitNativeEditorMock?: NativeEditorMock }).__orbitNativeEditorMock ?? null) : null)

export const nativeEditorAvailable = () => isIosApp || isAndroidApp || !!mock()

export function nativeEditorEnabled(): boolean {
  // the iPad app is native all the way: always its own editor
  if (isIosApp) return true
  try {
    // Android: its own native editor unless switched off (the classic editor stays a tap away)
    if (isAndroidApp) return localStorage.getItem(KEY) !== 'off'

    return nativeEditorAvailable() && localStorage.getItem(KEY) === 'on'
  } catch {
    return false
  }
}

export function setNativeEditorEnabled(on: boolean) {
  try {
    localStorage.setItem(KEY, on ? 'on' : 'off')
  } catch {
    /* ignore */
  }
}

/** documents the native editor can't show yet open in the classic editor */
export function nativeEditorCanOpen(_doc: OrbitDocument): boolean {
  return true
}

