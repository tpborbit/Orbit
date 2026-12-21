// iPad simulator self-test (CI only). Runs when the app is launched with ORBIT_SELFTEST=1:
// turns on the native editor, makes a test notebook and opens it. The native side then walks
// through the editor's features (see EditorSelfTest.swift) and logs "ORBITTEST" lines.
import { db } from '../../db/db'
import type { OrbitDocument } from '../../db/types'
import { newId, nowIso, toDateKey } from '../../lib/util'
import { setNativeEditorEnabled } from './nativeEditor'
import { OrbitNative, isAndroidApp, isIosApp } from '../../native'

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
  // study plan + Cornell: an exam, a page review, a Cornell notebook (they show on Today / Notebooks screenshots)
  setTimeout(() => void selfTestStudyPlan().catch((e) => console.log('ORBITTEST plan error FAIL', String(e))), 600)
  // flashcards: a deck with cards due (shows on Today), one answered
  setTimeout(() => void selfTestCards().catch((e) => console.log('ORBITTEST cards error FAIL', String(e))), 900)
  // the editor's saves are confirmed as they're stored: its journal on disk stays (nearly) empty while writing
  if (isIosApp) {
    let most = 0
    let checks = 0
    const t = setInterval(() => {
      void OrbitNative.editorJournal().then(({ json }) => {
        const n = (JSON.parse(json || '[]') as unknown[]).length
        most = Math.max(most, n)
        if (++checks === 8) {
          clearInterval(t)
          console.log(`ORBITTEST journal confirmed ${most <= 3 ? 'PASS' : 'FAIL'} (most waiting ${most})`)
        }
      }).catch((e) => console.log('ORBITTEST journal confirmed FAIL', String(e)))
    }, 10_000)
  }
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
      // until the page has loaded (pages load on first use), then a moment to settle
      const t0 = Date.now()
      await wait(1200)
      while (Date.now() - t0 < 9000 && document.body.innerText.includes('Loading…')) await wait(250)
      await wait(1000)
      console.log(`ORBITTEST snap ${theme}-${name}${Date.now() - t0 > 8000 ? '-slow' : ''}`)
      // the workflow looks for this line about once a second, then takes the picture
      await wait(2200)
    }
  }
  await db.settings.update('settings', { theme: prev ?? 'system' })
  console.log('ORBITTEST tour done')
}

/** exams, page reviews, Thai dates, the Cornell page (ORBITTEST "plan …" lines) */
async function selfTestStudyPlan() {
  const log = (name: string, ok: boolean, more = '') => console.log(`ORBITTEST plan ${name} ${ok ? 'PASS' : 'FAIL'} ${more}`)
  const m = await import('../studyPlan/studyPlan')
  const { setTaskDone } = await import('../../db/repo')
  const { cornellLines } = await import('../../canvas/cornell')
  // an exam typed in Thai, 15 days ahead by its date words
  const d = new Date(Date.now() + 15 * 864e5)
  const th = ['ม.ค.', 'ก.พ.', 'มี.ค.', 'เม.ย.', 'พ.ค.', 'มิ.ย.', 'ก.ค.', 'ส.ค.', 'ก.ย.', 'ต.ค.', 'พ.ย.', 'ธ.ค.'][d.getMonth()]
  const exam = await m.addExam(`สอบเภสัชวิทยา ${d.getDate()} ${th}`)
  log('exam added', !!exam && exam.title === 'สอบเภสัชวิทยา' && m.daysUntil(exam.dueDate ?? '') === 15, `${exam?.title} ${exam?.dueDate}`)
  await m.addExam('Anatomy practical next week')
  // a page review: tomorrow; done → the next one in 3 days; the same page isn't added twice
  const now = nowIso()
  const id = 'selftest-plan-doc'
  if (!(await db.documents.get(id)))
    await db.documents.add({
      id,
      title: 'Pharmacology L8',
      kind: 'notebook',
      pages: Array.from({ length: 2 }, () => ({ id: newId(), source: { kind: 'template' as const, template: 'cornell' as const }, width: 595.28, height: 841.89, rotation: 0 })),
      favorite: false,
      paper: 'white',
      isPlanner: false,
      createdAt: now,
      updatedAt: now,
    })
  const doc = await db.documents.get(id)
  const r1 = await m.scheduleReview(id, doc!.pages[1].id)
  const r2 = await m.scheduleReview(id, doc!.pages[1].id)
  log('review added', !!r1?.added && r1.task.reviewStep === 0 && m.daysUntil(r1.task.dueDate ?? '') === 1 && r1.task.title.endsWith('page 2'), r1?.task.title)
  log('review not twice', !!r2 && !r2.added)
  await setTaskDone(r1!.task.id, true)
  const next = await db.tasks.filter((t) => t.recurringFromId === r1!.task.id).first()
  log('next review', next?.reviewStep === 1 && m.daysUntil(next.dueDate ?? '') === 3 && next.pageId === doc!.pages[1].id, next?.dueDate)
  // one due today, for the Today screenshots
  const r3 = await m.scheduleReview(id, doc!.pages[0].id)
  if (r3) await db.tasks.update(r3.task.id, { dueDate: toDateKey() })
  // plan the exam: one "Study …" task for the notebook, then "Revise everything"
  if (exam) {
    const n1 = await m.planExam(exam.id, [id])
    const n2 = await m.planExam(exam.id, [id])
    log('exam plan', n1 === 2 && n2 === 0, `${n1} ${n2}`)
  }
  const c = cornellLines(595, 842)
  log('cornell lines', c.frame.length === 3 && c.rules.length >= 25, String(c.rules.length))
}

/** flashcards (ORBITTEST "cards …" lines): pasted lines become a deck; answers set when cards come back */
async function selfTestCards() {
  const log = (name: string, ok: boolean, more = '') => console.log(`ORBITTEST cards ${name} ${ok ? 'PASS' : 'FAIL'} ${more}`)
  const m = await import('../cards/cards')
  const deck = 'Pharmacology L14 · Autacoids'
  const list = m.parseCards(['Histamine H1 :: allergy, bronchoconstriction', 'Histamine H2 :: gastric acid secretion', 'Serotonin – 5-HT', 'ยาต้านฮิสตามีน = antihistamine', 'Bradykinin : vasodilation, pain'].join('\n'))
  const n = await m.addCards(deck, list)
  const again = await m.addCards(deck, list.slice(0, 2))
  log('deck added', n === 5 && again === 0, `${n} ${again}`)
  const cards = await db.cards.where('deck').equals(deck).toArray()
  const first = cards.find((c) => c.front === 'Histamine H1')!
  const r = await m.rateCard(first.id, 2)
  log('good → tomorrow', r?.interval === 1 && r.due > toDateKey(), r?.due)
  const sum = m.deckSummary(await db.cards.toArray()).find((d) => d.deck === deck)
  log('summary', sum?.total === 5 && sum.due === 4, JSON.stringify(sum))
}
