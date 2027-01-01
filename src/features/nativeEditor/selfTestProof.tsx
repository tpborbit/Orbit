/* The Android self-test's second part for the pages (CI only; the editor's is EditorProof.java): things that are
 * built but that nothing had seen running. Each step has its own time limit, cleans up after itself and logs
 * "ORBITTEST proof-<name> PASS|FAIL (why)"; none stops the others. */
import { createRoot } from 'react-dom/client'
import type { ReactNode } from 'react'
import { MemoryRouter } from 'react-router-dom'
import { db } from '../../db/db'
import { newId, nowIso, toDateKey } from '../../lib/util'
import { OrbitNative } from '../../native'

type Verdict = [boolean, string]
type Step = (cleanup: (f: () => unknown) => void) => Promise<Verdict>

const wait = (ms: number) => new Promise((r) => setTimeout(r, ms))
const snap = async (name: string) => {
  console.log(`ORBITTEST snap proof-${name}`)
  // the workflow looks for this line about once a second, then takes the picture
  await wait(2000)
}
async function until<T>(get: () => T | Promise<T>, ms = 3500): Promise<T | null> {
  for (const end = Date.now() + ms; Date.now() < end; await wait(150)) {
    const v = await get()
    if (v) return v
  }
  return null
}
const button = (words: string) => [...document.querySelectorAll('button')].find((b) => b.textContent?.trim() === words)
const says = (words: string) => document.body.innerText.toLowerCase().includes(words.toLowerCase())

/** something drawn over the app for a picture, then taken away */
function over(node: ReactNode, cleanup: (f: () => unknown) => void, cover = true) {
  const el = document.createElement('div')
  if (cover) el.style.cssText = 'position:fixed;inset:0;z-index:9999;overflow:auto;background:var(--bg,#fff)'
  document.body.appendChild(el)
  const root = createRoot(el)
  root.render(node)
  cleanup(() => {
    root.unmount()
    el.remove()
  })
  return el
}

const steps: Record<string, Step> = {
  'pdf-card-saved': async () => {
    const c = (await db.cards.toArray()).find((x) => x.back === 'a beta blocker')
    if (c) await db.cards.delete(c.id)
    return [!!c && c.front.includes('Propranolol'), c ? `“${c.front}” in ${c.deck}` : 'the card made from the PDF’s words is not in the decks']
  },
  'keep-awake': async (cleanup) => {
    cleanup(() => OrbitNative.keepAwake({ on: false }))
    const on = await OrbitNative.keepAwake({ on: true })
    const off = await OrbitNative.keepAwake({ on: false })
    return [!!on && on.on === true && !!off && off.on === false, `window flag on ${on ? on.on : '?'}, then ${off ? off.on : '?'}`]
  },
  'folder-zip': async (cleanup) => {
    const now = nowIso()
    const folder = { id: newId(), name: 'Proof folder', createdAt: now, updatedAt: now }
    const sub = { id: newId(), name: 'Inside', parentId: folder.id, createdAt: now, updatedAt: now }
    const doc = (title: string, folderId: string) => ({ id: newId(), title, kind: 'notebook' as const, pages: [{ id: newId(), source: { kind: 'template' as const, template: 'lined' as const }, width: 595, height: 842, rotation: 0 }], favorite: false, paper: 'white' as const, isPlanner: false, folderId, createdAt: now, updatedAt: now })
    const docs = [doc('First', folder.id), doc('Second', sub.id)]
    cleanup(async () => {
      await db.documents.bulkDelete(docs.map((d) => d.id))
      await db.folders.bulkDelete([folder.id, sub.id])
    })
    await db.folders.bulkAdd([folder, sub] as never)
    await db.documents.bulkAdd(docs)
    const { folderZip } = await import('../folders/exportFolder')
    const zip = await folderZip(folder as never)
    const { unzipSync } = await import('fflate')
    const names = zip ? Object.keys(unzipSync(zip)) : []
    return [names.includes('First.orbit.pdf') && names.includes('Inside/Second.orbit.pdf'), names.join(', ') || 'no zip']
  },
  'study-log-old': async (cleanup) => {
    const { addLearned, removeLearned } = await import('../studyLog/studyLog')
    const day = (n: number) => toDateKey(new Date(Date.now() - n * 864e5))
    const days = [day(3), day(10)]
    cleanup(async () => {
      for (const d of days) await removeLearned(d, 0)
      button('Done')?.click()
    })
    await addLearned('Proof: warfarin and vitamin K', days[0])
    await addLearned('Proof: ten days old', days[1])
    location.hash = '#/'
    const open = await until(() => [...document.querySelectorAll('button')].find((b) => b.textContent?.startsWith('Last 2 weeks')))
    if (!open) return [false, 'no “Last 2 weeks” on Today']
    open.scrollIntoView({ block: 'center' })
    open.click()
    const seen = await until(() => says('What you learned') && says('ten days old') && says('warfarin and vitamin K'), 2000)
    await snap('study-log-old')
    return [!!seen, seen ? 'older lines listed' : 'older lines not shown']
  },
  'catch-up': async (cleanup) => {
    const m = await import('../studyPlan/studyPlan')
    const { catchUpNow } = await import('../studyPlan/autoCatchUp')
    const docId = 'selftest-plan-doc'
    const exam = await m.addExam('Proof exam next week')
    if (!exam?.dueDate) return [false, 'no exam made']
    const mine = () => db.tasks.filter((t) => t.id !== exam.id && (t.documentId === docId || (t.tags ?? []).includes('exam-prep')) && t.createdAt >= exam.createdAt).toArray()
    cleanup(async () => db.tasks.bulkDelete([exam.id, ...(await mine()).map((t) => t.id)]))
    await m.planExam(exam.id, [docId])
    const yesterday = toDateKey(new Date(Date.now() - 864e5))
    const left = (await mine())[0]
    if (!left) return [false, 'no study task to leave behind']
    await db.tasks.update(left.id, { dueDate: yesterday })
    const moved = await catchUpNow()
    const now = await db.tasks.get(left.id)
    location.hash = '#/tasks'
    await wait(900)
    await snap('catch-up')
    return [moved >= 1 && !!now?.dueDate && now.dueDate >= toDateKey(), `${moved} moved, ${yesterday} → ${now?.dueDate}`]
  },
  'deck-link': async (cleanup) => {
    const m = await import('../studyPlan/studyPlan')
    const exam = await m.addExam('Proof deck exam next week')
    if (!exam) return [false, 'no exam made']
    const practice = () => db.tasks.filter((t) => t.id !== exam.id && (t.tags ?? []).includes('deck:ANS drugs') && t.createdAt >= exam.createdAt).toArray()
    cleanup(async () => db.tasks.bulkDelete([exam.id, ...(await practice()).map((t) => t.id)]))
    await m.planExam(exam.id, [], new Date(), ['ANS drugs'])
    const linked = (await db.tasks.get(exam.id))?.tags?.includes('deck:ANS drugs')
    const made = await practice()
    location.hash = '#/tasks'
    await wait(900)
    await snap('deck-link')
    return [!!linked && made.length >= 1, `exam linked ${!!linked}, ${made.length} practice task(s)`]
  },
  'whiteboard-name': async (cleanup) => {
    location.hash = '#/workspace'
    const add = await until(() => button('New board'))
    if (!add) return [false, 'no New board button']
    add.click()
    cleanup(() => (document.querySelector('[data-testid="ask-ok"]')?.closest('[role="dialog"]')?.querySelector('[aria-label="Close"]') as HTMLElement | null)?.click())
    cleanup(() => window.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape' })))
    const asked = await until(() => document.querySelector('[data-testid="ask-ok"]'), 2000)
    await snap('whiteboard-name')
    return [!!asked, asked ? 'asks for the name first' : 'no question']
  },
  'import-choices': async (cleanup) => {
    const { PDFDocument } = await import('pdf-lib')
    const pdf = await PDFDocument.create()
    pdf.addPage()
    const file = new File([(await pdf.save()) as BlobPart], 'Proof import.pdf', { type: 'application/pdf' })
    const { ImportPdfDialog } = await import('../../pdf/ImportDialog')
    over(
      <MemoryRouter>
        <ImportPdfDialog open onClose={() => {}} initialFiles={[file]} />
      </MemoryRouter>,
      cleanup,
      false,
    )
    const ok = await until(() => says('On a board') && says('Import here'))
    await snap('import-choices')
    return [!!ok, ok ? 'Notebook, Planner, On a board, Import here' : 'the choices did not show']
  },
  'sign-in-screens': async (cleanup) => {
    const { GateSheet, GateSignIn } = await import('../../sync/GateScreens')
    const el = over(
      <GateSheet big>
        <GateSignIn online={false} />
      </GateSheet>,
      cleanup,
    )
    const ok = await until(() => /create account/i.test(el.innerText) && /sign in/i.test(el.innerText), 2000)
    await snap('sign-in')
    return [!!ok, ok ? 'drawn (nothing signed in)' : 'not drawn']
  },
  'waiting-screens': async (cleanup) => {
    const { GateSheet } = await import('../../sync/GateScreens')
    const { WaitingForApproval } = await import('../../sync/Access')
    const { AccountChoice } = await import('../../sync/AccountSection')
    const el = over(
      <GateSheet>
        <WaitingForApproval status="pending" />
        <AccountChoice />
      </GateSheet>,
      cleanup,
    )
    const ok = await until(() => /different account/i.test(el.innerText), 2000)
    await snap('waiting-screens')
    return [!!ok, ok ? 'waiting for approval and keep-or-clear drawn (pictures only)' : 'not drawn']
  },
}

/** the main tour from the first card to the last, through the Android editor and back, pressing Next all the way; then a
 *  tour that only lives in a notebook (its steps are pressed by Walk.java) */
async function walkProof(): Promise<Verdict> {
  const { startWalk, useWalk } = await import('../walk/store')
  const { startNotebookTour } = await import('../walk/bridge')
  const { useNativeEditorOpen } = await import('./openState')
  const before = new Set((await db.documents.toCollection().primaryKeys()) as string[])
  const steps: string[] = []
  let inEditor = false
  location.hash = '#/'
  await wait(800)
  startWalk('main')
  let last = ''
  for (const end = Date.now() + 100_000; Date.now() < end && (useWalk.getState().run || !steps.length); await wait(250)) {
    if (useNativeEditorOpen.getState().open) {
      inEditor = true
      continue
    }
    const step = document.querySelector<HTMLElement>('[data-testid="walk"]')?.dataset.step ?? ''
    const next = document.querySelector<HTMLElement>('[data-testid="walk-next"]')
    if (!step || step === last || !next) continue
    last = step
    steps.push(step)
    await wait(700)
    console.log(`ORBITTEST snap walk-${step}`)
    await wait(1800)
    // (the done ones go on by themselves)
    if (document.querySelector<HTMLElement>('[data-testid="walk"]')?.dataset.step === step) document.querySelector<HTMLElement>('[data-testid="walk-next"]')?.click()
  }
  const main = inEditor && steps[0] === 'hello' && steps.at(-1) === 'bye' && !useWalk.getState().run
  console.log(`ORBITTEST proof-walk-main ${main ? 'PASS' : 'FAIL'} (${steps.join(' ')}${inEditor ? ', through the editor' : ', the editor never opened'})`)
  // (the editor still open would count as the practice notebook)
  if (useNativeEditorOpen.getState().open) return [false, 'the main tour left the editor open']
  await startNotebookTour('tools')
  const opened = await until(() => useNativeEditorOpen.getState().open, 15_000)
  const { seen } = await import('../walk/store')
  const done = opened && (await until(() => seen().includes('tools'), 60_000))
  await wait(1500)
  location.hash = '#/'
  const made = ((await db.documents.toCollection().primaryKeys()) as string[]).filter((id) => !before.has(id))
  await db.documents.bulkDelete(made)
  return [!!done, done ? 'the Tools tour ran to its end in the practice notebook' : opened ? 'the tour did not end' : 'the practice notebook did not open']
}

/** a Word and a PowerPoint file in Thai, read by Samut's own reader and looked at (the workflow puts the two in the app) */
async function officeProof() {
  for (const name of ['thai.docx', 'thai.pptx']) {
    let line: string
    try {
      const r = await fetch(new URL(`office/${name}`, document.baseURI.split('#')[0]))
      const bytes = r.ok ? await r.arrayBuffer() : null
      if (!bytes || new Uint8Array(bytes)[0] !== 0x50) line = 'SKIP (no sample in this build)'
      else {
        const t = performance.now()
        const { officeToPdf } = await import('../../import/office')
        const pdf = await officeToPdf(new File([bytes], name))
        const ms = Math.round(performance.now() - t)
        const { importAnyFile } = await import('../../pdf/ImportDialog')
        const { doc } = await importAnyFile(new File([pdf], name + '.pdf', { type: 'application/pdf' }))
        location.hash = `#/documents`
        await wait(2500)
        await snap(name.replace('.', '-'))
        await db.documents.delete(doc.id)
        line = `PASS (${doc.pages.length} pages, ${Math.round(pdf.size / 1024)} KB in ${ms} ms)`
      }
    } catch (e) {
      line = `FAIL (${String(e)})`
    }
    console.log(`ORBITTEST proof-office-${name.split('.')[1]} ${line}`)
  }
}

const LIMIT = 6000

export async function selfTestProof() {
  const start = Date.now()
  for (const [name, step] of Object.entries(steps)) {
    const undo: (() => unknown)[] = []
    let line: string
    try {
      if (Date.now() - start > 60_000) throw new Error('out of time')
      // (a picture's wait comes on top of the limit)
      const [ok, why] = await Promise.race([step((f) => undo.push(f)), wait(LIMIT + 2000).then((): Verdict => [false, 'no answer in time'])])
      line = `${ok ? 'PASS' : 'FAIL'} (${why})`
    } catch (e) {
      line = `FAIL (${String(e)})`
    }
    console.log(`ORBITTEST proof-${name} ${line}`)
    for (const f of undo.reverse())
      try {
        await Promise.race([f(), wait(2000)])
      } catch {
        /* the next step still runs */
      }
    await wait(300)
  }
  await officeProof()
  const [ok, why] = await walkProof().catch((e): Verdict => [false, String(e)])
  console.log(`ORBITTEST proof-walk-notebook ${ok ? 'PASS' : 'FAIL'} (${why})`)
  location.hash = '#/'
}
