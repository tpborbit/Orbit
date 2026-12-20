// iPad simulator self-test (CI only). Runs when the app is launched with ORBIT_SELFTEST=1:
// turns on the native editor, makes a test notebook and opens it. The native side then walks
// through the editor's features (see EditorSelfTest.swift) and logs "ORBITTEST" lines.
import { db } from '../../db/db'
import type { OrbitDocument } from '../../db/types'
import { newId, nowIso } from '../../lib/util'
import { setNativeEditorEnabled } from './nativeEditor'
import { isAndroidApp, isIosApp } from '../../native'

export async function prepareSelfTest() {
  console.log('ORBITTEST js prepare')
  setNativeEditorEnabled(true)
  const id = 'selftest-doc'
  if (!(await db.documents.get(id))) {
    const now = nowIso()
    const doc: OrbitDocument = {
      id,
      title: 'Self-test notebook',
      kind: 'notebook',
      pages: Array.from({ length: 3 }, () => ({ id: newId(), source: { kind: 'template', template: 'lined' }, width: 595.28, height: 841.89, rotation: 0 })),
      favorite: false,
      paper: 'white',
      isPlanner: false,
      createdAt: now,
      updatedAt: now,
    }
    await db.documents.add(doc)
  }
  // the sync folder checks, before the notebook opens
  // (sync folders are iPad only)
  if (isIosApp) setTimeout(() => void import('../sync/folderSync').then((m) => m.selfTestSync()), 1500)
  // Android: after the editor checks, every page (light, then dark) in named screenshots
  if (isAndroidApp) setTimeout(() => void androidTour(), 96000)
  // first a few seconds on the home screen (pets), then the notebook
  setTimeout(() => {
    console.log('ORBITTEST js open doc')
    location.hash = `#/doc/${id}`
  }, 8000)
  window.addEventListener('error', (e) => console.error('ORBITTEST js error', e.message))
  window.addEventListener('unhandledrejection', (e) => console.error('ORBITTEST js rejection', String(e.reason)))
}

/** every page of the app, light then dark; "ORBITTEST snap <name>" asks the workflow for a screenshot */
async function androidTour() {
  const pages: [string, string][] = [
    ['/', 'today'],
    ['/planner', 'planner'],
    ['/tasks', 'tasks'],
    ['/projects', 'projects'],
    ['/focus', 'focus'],
    ['/study', 'study'],
    ['/analytics', 'insights'],
    ['/workspace', 'workspace'],
    ['/settings', 'settings'],
    ['/documents', 'notebooks'],
  ]
  const wait = (ms: number) => new Promise((r) => setTimeout(r, ms))
  const prev = (await db.settings.get('settings'))?.theme
  for (const theme of ['light', 'dark'] as const) {
    await db.settings.update('settings', { theme })
    for (const [route, name] of pages) {
      location.hash = `#${route}`
      await wait(2600)
      console.log(`ORBITTEST snap ${theme}-${name}`)
      await wait(900)
    }
  }
  await db.settings.update('settings', { theme: prev ?? 'system' })
  console.log('ORBITTEST tour done')
}
