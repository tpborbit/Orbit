import './lib/polyfills'
import { isAndroidApp, isIosApp, isNativeApp, OrbitNative } from './native'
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

// iPad: sync folders (iCloud Drive, Google Drive, OneDrive…): the library is read from them at start
// writing the iPad's editor kept because the web app was ended before storing it: stored now, before anything else
if (isIosApp || isAndroidApp) void import('./features/nativeEditor/journal').then((m) => m.replayEditorJournal()).catch((e) => console.warn('[orbit] editor journal', e))
// (what changes before that is noted from the start; Android: the one folder chosen, off until then)
if (isIosApp || isAndroidApp)
  void import('./features/sync/folderSync').then((m) => {
    m.watchChanges()
    setTimeout(() => void m.startFolderSync(), 2500)
  })

// iPad: Orbit windows side by side stay in step
if (isIosApp) void import('./features/nativeShell/windowSync').then((m) => m.startWindowSync())

// iPad simulator / Android emulator self-test (CI only): skip sign-in, open a test notebook
if (isIosApp || isAndroidApp) {
  const timeout = new Promise<{ on: boolean }>((r) => setTimeout(() => r({ on: false }), 2500))
  const asked = OrbitNative.selfTest().catch(() => ({ on: false }))
  let begun = false
  // a very slow test Mac answers after the app has started without it: start again, now as the test (never on a real iPad)
  void asked.then(({ on }) => on && begun && location.reload())
  void Promise.race([asked, timeout]).then(async ({ on }) => {
    begun = true
    if (on) {
      ;(window as unknown as { __orbitSelfTest?: boolean }).__orbitSelfTest = true
      await import('./features/nativeEditor/selfTest').then((m) => m.prepareSelfTest()).catch((e) => console.error('ORBITTEST prepare failed', e))
    }
    render()
    // start time: from the page starting to load to the first frame drawn (scripts read, the app rendered)
    if (on) requestAnimationFrame(() => setTimeout(() => console.log(`ORBITTEST timing boot ${Math.round(performance.now())}ms`), 0))
  })
  // the editor (and the canvas library, PDF export) load a few seconds after start, while nothing else
  // happens, so the first notebook still opens at once without slowing the start itself
  setTimeout(() => {
    void import('./pages/DocumentPage').catch(() => {})
    void import('./features/nativeEditor/nativeEditor').catch(() => {})
  }, 3000)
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
