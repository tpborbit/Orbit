// iPad simulator self-test (CI only). Runs when the app is launched with ORBIT_SELFTEST=1:
// turns on the native editor, makes a test notebook and opens it. The native side then walks
// through the editor's features (see EditorSelfTest.swift) and logs "ORBITTEST" lines.
import { db } from '../../db/db'
import type { OrbitDocument } from '../../db/types'
import { newId, nowIso } from '../../lib/util'
import { setNativeEditorEnabled } from './nativeEditor'
import { isIosApp } from '../../native'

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
  // first a few seconds on the home screen (pets), then the notebook
  setTimeout(() => {
    console.log('ORBITTEST js open doc')
    location.hash = `#/doc/${id}`
  }, 8000)
  window.addEventListener('error', (e) => console.error('ORBITTEST js error', e.message))
  window.addEventListener('unhandledrejection', (e) => console.error('ORBITTEST js rejection', String(e.reason)))
}
