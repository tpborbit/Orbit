import './lib/polyfills'
import { isIosApp, isNativeApp, OrbitNative } from './native'
import { StrictMode } from 'react'
import { createRoot } from 'react-dom/client'
import './index.css'
import '@fontsource-variable/nunito/index.css'
import { App } from './app/App'

const render = () =>
  createRoot(document.getElementById('root')!).render(
    <StrictMode>
      <App />
    </StrictMode>,
  )

// the native editor's own copy of each notebook: notice changes made elsewhere (before anything is written)
if (isIosApp) void import('./features/nativeEditor/nativeCopy').then((m) => m.watchNativeCopies())

// iPad simulator self-test (CI only, launched with ORBIT_SELFTEST=1): skip sign-in, open a test notebook
if (isIosApp) {
  const timeout = new Promise<{ on: boolean }>((r) => setTimeout(() => r({ on: false }), 800))
  void Promise.race([OrbitNative.selfTest().catch(() => ({ on: false })), timeout]).then(async ({ on }) => {
    if (on) {
      ;(window as unknown as { __orbitSelfTest?: boolean }).__orbitSelfTest = true
      await import('./features/nativeEditor/selfTest').then((m) => m.prepareSelfTest()).catch((e) => console.error('ORBITTEST prepare failed', e))
    }
    render()
  })
} else render()

// Offline app shell (production builds only)
// (not in the iPad app: its files are already inside the app)
if (import.meta.env.PROD && !isNativeApp && 'serviceWorker' in navigator) {
  window.addEventListener('load', () => {
    navigator.serviceWorker.register('./sw.js').catch(() => {
      /* offline support unavailable (e.g. private browsing) */
    })
  })
}
