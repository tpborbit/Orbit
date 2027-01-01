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
    if (isAndroidApp) await addPdfPage(id).catch((e) => console.log('ORBITTEST pdf page FAIL', String(e)))
    if (isAndroidApp) await db.videos.add({ id: 'selftest-video', videoId: 'M7lc1UVf-VE', url: 'https://www.youtube.com/watch?v=M7lc1UVf-VE', title: 'A video for the self-test', category: 'All', tags: [], favorite: false, createdAt: now, updatedAt: now } as never).catch((e) => console.log('ORBITTEST video FAIL', String(e)))
    if (isAndroidApp) await addGif(id).catch((e) => console.log('ORBITTEST gif FAIL', String(e)))
  }
  // the sync folder checks, before the notebook opens
  // (sync folders are iPad only)
  if (isIosApp) setTimeout(() => void import('../sync/folderSync').then((m) => m.selfTestSync()), 1500)
  // Android: after the editor checks, every page (light, then dark) in named screenshots
  if (isAndroidApp) setTimeout(() => void afterEditor().then(androidTour), 40000)
  // study plan + Cornell: an exam, a page review, a Cornell notebook (they show on Today / Notebooks screenshots)
  setTimeout(() => void selfTestStudyPlan().catch((e) => console.log('ORBITTEST plan error FAIL', String(e))), 600)
  setTimeout(() => void selfTestIdeas().catch((e) => console.log('ORBITTEST ideas error FAIL', String(e))), 2200)
  setTimeout(() => void selfTestHandout(id).catch((e) => console.log('ORBITTEST handout FAIL', String(e))), 5000)
  // flashcards: a deck with cards due (shows on Today), one answered
  setTimeout(() => void selfTestCards().catch((e) => console.log('ORBITTEST cards error FAIL', String(e))), 900)
  // the editor's saves are confirmed as they're stored: its journal on disk stays (nearly) empty while writing
  if (isIosApp || isAndroidApp) {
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
    // (a slow Mac is still starting the pages then, and goes back to Today: once more until it is open)
    void (async () => {
      const { useNativeEditorOpen } = await import('./openState')
      for (let i = 0; i < 12; i++) {
        await new Promise((r) => setTimeout(r, 10_000))
        if (useNativeEditorOpen.getState().open) return
        console.log('ORBITTEST js open doc again')
        location.hash = '#/'
        await new Promise((r) => setTimeout(r, 300))
        location.hash = `#/doc/${id}`
      }
    })()
  }, 11000)
  window.addEventListener('error', (e) => console.error('ORBITTEST js error', e.message))
  window.addEventListener('unhandledrejection', (e) => console.error('ORBITTEST js rejection', String(e.reason)))
}

/** the editor has closed (its own tour takes a few minutes) */
async function afterEditor() {
  const { useNativeEditorOpen } = await import('./openState')
  for (let i = 0; i < 600 && useNativeEditorOpen.getState().open; i++) await new Promise((r) => setTimeout(r, 1000))
  await new Promise((r) => setTimeout(r, 16000))
}

/** a PDF page with words and a link, for the Android editor's PDF checks */
async function addPdfPage(docId: string) {
  const { PDFDocument, StandardFonts } = await import('pdf-lib')
  const pdf = await PDFDocument.create()
  const page = pdf.addPage([595.28, 841.89])
  const font = await pdf.embedFont(StandardFonts.Helvetica)
  page.drawText('Propranolol is a non-selective beta blocker.', { x: 60, y: 740, size: 18, font })
  page.drawText('Contraindications: asthma, severe bradycardia, heart block.', { x: 60, y: 700, size: 14, font })
  // for selfTest proof (EditorProof.java): a link to a second page (200–220 points from the top), a form field
  // (255–275) and an outline
  const { PDFName, PDFHexString } = await import('pdf-lib')
  const two = pdf.addPage([595.28, 841.89])
  two.drawText('Chapter two', { x: 60, y: 740, size: 18, font })
  page.drawText('Go to chapter two', { x: 60, y: 627, size: 14, font })
  const ctx = pdf.context
  page.node.addAnnot(ctx.register(ctx.obj({ Type: 'Annot', Subtype: 'Link', Rect: [60, 622, 260, 642], Border: [0, 0, 0], Dest: [two.ref, 'Fit'] })))
  const field = pdf.getForm().createTextField('proof.name')
  field.addToPage(page, { x: 60, y: 567, width: 220, height: 20 })
  const root = ctx.nextRef()
  const [o1, o2] = [ctx.nextRef(), ctx.nextRef()]
  const item = (title: string, to: typeof two, more: Record<string, unknown>) => ctx.obj({ Title: PDFHexString.fromText(title), Parent: root, Dest: [to.ref, 'Fit'], ...more } as never)
  ctx.assign(o1, item('Proof chapter one', page, { Next: o2 }))
  ctx.assign(o2, item('Proof chapter two', two, { Prev: o1 }))
  ctx.assign(root, ctx.obj({ Type: 'Outlines', First: o1, Last: o2, Count: 2 }))
  pdf.catalog.set(PDFName.of('Outlines'), root)
  const bytes = await pdf.save()
  const fid = newId()
  await db.files.add({ id: fid, name: 'Self-test.pdf', type: 'application/pdf', size: bytes.byteLength, blob: new Blob([bytes as BlobPart], { type: 'application/pdf' }), createdAt: nowIso() })
  const d = await db.documents.get(docId)
  if (d) await db.documents.update(docId, { pages: [...d.pages, ...[1, 0].map((index) => ({ id: newId(), source: { kind: 'pdf' as const, index, fileId: fid }, width: 595.28, height: 841.89, rotation: 0 }))] })
}

/** a moving picture on the second page: it plays (two screenshots, a moment apart) */
async function addGif(docId: string) {
  const { makeObject } = await import('../../canvas/store')
  const { storeImage } = await import('../../lib/files')
  const bytes = Uint8Array.from(atob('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'), (c) => c.charCodeAt(0))
  const img = await storeImage(new File([bytes], 'Self-test.gif', { type: 'image/gif' }))
  const d = await db.documents.get(docId)
  if (d) await db.canvasObjects.add(makeObject('image', `${docId}:${d.pages[1].id}`, 1, { x: 60, y: 90, width: 220, height: 220 }, { fileId: img.id, naturalWidth: 80, naturalHeight: 80 }))
}

/** the notebook as a handout: 3 slides a page, its words still there */
async function selfTestHandout(docId: string) {
  const { handoutOf } = await import('../../pdf/handout')
  const { canvasData } = await import('./snapshots')
  const d = await db.documents.get(docId)
  if (!d) return
  const bytes = await handoutOf(d, await canvasData(d), 3, 'Handout')
  const { PDFDocument } = await import('pdf-lib')
  const n = (await PDFDocument.load(bytes)).getPageCount()
  console.log(`ORBITTEST handout ${n === Math.ceil(d.pages.length / 3) ? 'PASS' : 'FAIL'} (${d.pages.length} pages on ${n}, ${Math.round(bytes.length / 1024)} kB)`)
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
  await import('./selfTestProof').then((m) => m.selfTestProof()).catch((e) => console.log('ORBITTEST proof-web FAIL', String(e)))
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
  // Anki: this deck out as an .apkg and back in (SQLite in WebAssembly, in the app's own WebView)
  try {
    const t0 = Date.now()
    const anki = await import('../cards/anki')
    const f = await anki.exportAnkiDeck(deck)
    const imp = await import('../cards/importFile')
    const p = await imp.previewCardsFile(f)
    log('anki export → preview', p.total === 5 && !p.error, `${p.total} ${p.error ?? ''} ${Date.now() - t0}ms`)
    const r2 = await imp.confirmCardsImport(p.importId, { keepProgress: true, into: 'Anki round trip' })
    const back = await db.cards.where('deck').equals('Anki round trip').toArray()
    log('anki import', r2.added === 5 && back.length === 5 && back.some((c) => c.interval === 1), `${r2.added} ${back.length}`)
    const txt = await imp.previewCardsFile(new File(['Atropine\tmuscarinic antagonist\nACh\tacetylcholine'], 'Quizlet set.txt'))
    log('text import preview', txt.total === 2 && txt.separator === 'tab', `${txt.total} ${txt.separator}`)
    imp.cancelCardsImport(txt.importId)
    const { WORD_LIST_PDF } = await import('../cards/wordListPdf')
    const { zipSync } = await import('fflate')
    const pdf = new TextEncoder().encode(WORD_LIST_PDF)
    const list = await imp.previewCardsFile(new File([zipSync({ 'Words/Word list.pdf': pdf }) as BlobPart], 'Words.zip'))
    log('pdf word list in a zip', list.total === 4 && list.decks[0]?.name === 'Word list', `${list.total} ${list.error ?? ''}`)
    imp.cancelCardsImport(list.importId)
    await m.deleteDeck('Anki round trip')
  } catch (e) {
    log('anki', false, String(e))
  }
  // Today's summary for the native shell (docs/flashcards.md)
  const info = (await import('../cards/summary')).cardsInfo(await db.cards.toArray(), await db.tasks.toArray())
  log('cardsInfo', info.dueToday >= 4 && info.decks.some((d) => d.deck === deck), `${info.dueToday} due · ${info.decks.length} decks · ring ${info.ring}`)
}

/** study log, flashcards quiz and highlight cards (ORBITTEST "ideas …" lines), and Today and the quiz pictured */
async function selfTestIdeas() {
  const log = (name: string, ok: boolean, more = '') => console.log(`ORBITTEST ideas ${name} ${ok ? 'PASS' : 'FAIL'} ${more}`)
  const { addLearned, recentLearned } = await import('../studyLog/studyLog')
  const { addCards, makeQuiz } = await import('../cards/cards')
  const { clozeCards } = await import('../cards/fromHighlights')
  await addLearned('Atropine blocks muscarinic receptors')
  const today = (await recentLearned(1))[0]
  log('study log line kept', !!today?.items.includes('Atropine blocks muscarinic receptors'))
  await addCards('ANS drugs', [
    { front: 'Atropine', back: 'antimuscarinic' },
    { front: 'Propranolol', back: 'beta blocker' },
    { front: 'Salbutamol', back: 'beta-2 agonist' },
    { front: 'Pilocarpine', back: 'muscarinic agonist' },
  ])
  const quiz = makeQuiz((await db.cards.where('deck').equals('ANS drugs').toArray()))
  log('quiz made', quiz.length === 4 && quiz.every((q) => q.options.length === 4))
  const text = 'Histamine is stored in mast cells. It acts on H1 receptors.'
  const glyphs = [...text].map((ch, i) => ({ ch, x: i * 6, y: 100, w: 6, h: 10, sep: '' }))
  const at = text.indexOf('mast cells')
  const c = clozeCards(glyphs, [{ box: { x: at * 6, y: 100, w: 60, h: 10 } }])
  log('highlight card', c[0]?.front === 'Histamine is stored in _____.' && c[0]?.back === 'mast cells', JSON.stringify(c[0] ?? null))
  // Today with the new cards, then the quiz (native), each pictured
  location.hash = '#/'
  await new Promise((r) => setTimeout(r, 1500))
  console.log('ORBITTEST snap ideas-today')
  await new Promise((r) => setTimeout(r, 1200))
  void OrbitNative.shellReply({ json: JSON.stringify({ kind: 'selfTestQuiz', deck: 'ANS drugs' }) })
  await new Promise((r) => setTimeout(r, 1300))
  console.log('ORBITTEST snap ideas-quiz')
}
