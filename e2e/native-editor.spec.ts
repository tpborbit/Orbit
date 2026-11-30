import { expect, test, type Page } from '@playwright/test'
import { freshApp, table } from './helpers'

type Obj = { id: string; ownerId: string; type: string }
type Doc = { id: string; title: string; lastPageId?: string; pages: Array<{ id: string }> }
type Opened = { config: { docId: string; pages: Array<{ id: string; kind: string; fileId?: string; index?: number }>; objects: Obj[]; tools: { tool: string; ink: Record<string, { color: string }> } } }

/** pretend to be the iPad's native editor: remember what it was given; the test saves and closes */
async function installMock(page: Page) {
  await page.addInitScript(() => {
    const w = window as unknown as Record<string, unknown>
    w.__orbitNativeEditorMock = {
      open(config: unknown, save: (j: string) => void, close: (r: unknown) => void, request: (j: string) => void) {
        w.__nativeOpened = { config }
        w.__nativeRequest = request
        w.__nativeResumed = []
        w.__nativeExtras = []
        w.__nativeSave = save
        w.__nativeClose = close
      },
      resume(json: string) {
        ;(w.__nativeResumed as unknown[]).push(JSON.parse(json))
      },
      snapshots(json: string) {
        ;(w.__nativeExtras as unknown[]).push(JSON.parse(json))
      },
    }
  })
}

async function importPlanner(page: Page) {
  await page.goto('/#/documents')
  await page.getByTestId('import-pdf').click()
  const fc = page.waitForEvent('filechooser')
  await page.getByTestId('choose-pdf').click()
  await (await fc).setFiles('e2e/fixtures/planner.pdf')
  await page.getByTestId('import-confirm').click()
  await expect(page.getByTestId('editor')).toHaveAttribute('data-ready', 'true')
}

test('native editor (beta): opens documents when switched on, stores its strokes, hands over to the classic editor', async ({ page }) => {
  await page.setViewportSize({ width: 1180, height: 820 })
  await installMock(page)
  await freshApp(page, '/documents')
  await importPlanner(page)
  const doc = (await table<Doc>(page, 'documents'))[0]

  // off by default: the classic editor opened above; switch it on in Settings
  await page.goto('/#/settings')
  await page.getByRole('switch', { name: 'Native editor (beta)' }).click()
  await page.goto('/#/documents')
  await page.getByRole('button', { name: `Open ${doc.title}` }).first().click()
  await expect(page.getByTestId('native-editor-open')).toBeVisible()
  await expect.poll(() => page.evaluate(() => !!(window as unknown as { __nativeOpened?: unknown }).__nativeOpened)).toBe(true)
  const opened = (await page.evaluate(() => (window as unknown as { __nativeOpened: unknown }).__nativeOpened)) as Opened
  expect(opened.config.docId).toBe(doc.id)
  expect(opened.config.pages).toHaveLength(doc.pages.length)
  expect(opened.config.pages[0]).toMatchObject({ kind: 'pdf', index: 0 })
  expect(opened.config.pages[0].fileId).toBeTruthy()
  expect(opened.config.tools.ink.fountain.color).toBeTruthy()

  // the native editor saves a stroke → it's stored like the classic editor's (and synced)
  const owner = `${doc.id}:${doc.pages[1].id}`
  await page.evaluate((owner) => {
    const now = new Date().toISOString()
    const stroke = { id: 'native00001', ownerId: owner, type: 'stroke', x: 10, y: 10, width: 40, height: 20, rotation: 0, z: 1, locked: false, data: { tool: 'fountain', color: '#1d1d1f', size: 2, opacity: 1, points: [0, 0, 0.5, 20, 5, 0.6, 30, 10, 0.5], pressure: true }, createdAt: now, updatedAt: now }
    ;(window as unknown as { __nativeSave: (j: string) => void }).__nativeSave(JSON.stringify({ put: [stroke], del: [] }))
  }, owner)
  await expect.poll(async () => (await table<Obj>(page, 'canvasObjects')).map((o) => o.id)).toEqual(['native00001'])

  // "Classic editor": the same document opens in the classic editor, on the page that was shown, with the new stroke
  await page.evaluate((pageId) => (window as unknown as { __nativeClose: (r: unknown) => void }).__nativeClose({ reason: 'classic', pageId, tools: { tool: 'highlighter', penType: 'ballpoint', ink: { highlighter: { color: '#5ac8fa' } } } }), doc.pages[1].id)
  await expect(page.getByTestId('editor')).toHaveAttribute('data-ready', 'true')
  await expect(page).toHaveURL(new RegExp(`page=${doc.pages[1].id}`))
  // the pens chosen there are remembered
  const opts = await page.evaluate(() => JSON.parse(localStorage.getItem('orbit-tool-options') || '{}'))
  expect(opts.penType).toBe('ballpoint')
  expect(opts.ink.highlighter.color).toBe('#5ac8fa')

  // "Back" from the native editor returns to the library
  await page.goto('/#/documents')
  await page.evaluate(() => delete (window as unknown as { __nativeOpened?: unknown }).__nativeOpened)
  await page.getByRole('button', { name: `Open ${doc.title}` }).first().click()
  await expect.poll(() => page.evaluate(() => !!(window as unknown as { __nativeOpened?: unknown }).__nativeOpened)).toBe(true)
  await page.evaluate(() => (window as unknown as { __nativeClose: (r: unknown) => void }).__nativeClose({ reason: 'back' }))
  await expect(page).toHaveURL(/#\/documents/)
})

test('native editor: cards and other items arrive as images drawn by the web app (text is drawn natively); PDF planner links arrive too', async ({ page }) => {
  await page.setViewportSize({ width: 1180, height: 820 })
  await installMock(page)
  await freshApp(page, '/documents')
  await importPlanner(page)
  const doc = (await table<Doc>(page, 'documents'))[0]
  // a text box on page 1 (as the classic editor would save it)
  await page.evaluate(
    ([owner]) =>
      new Promise<void>((res) => {
        const req = indexedDB.open('orbit')
        req.onsuccess = () => {
          const db = req.result
          const now = new Date().toISOString()
          const tx = db.transaction('canvasObjects', 'readwrite')
          tx.objectStore('canvasObjects').put({ id: 'card0000001', ownerId: owner, type: 'calendar', x: 60, y: 120, width: 220, height: 180, rotation: 0, z: 1, locked: false, data: {}, createdAt: now, updatedAt: now })
          tx.objectStore('canvasObjects').put({ id: 'text0000001', ownerId: owner, type: 'text', x: 60, y: 320, width: 220, height: 60, rotation: 0, z: 2, locked: false, data: { variant: 'sticky', text: 'Native hello', color: '#1d1d1f', fontSize: 20, font: 'sans' }, createdAt: now, updatedAt: now })
          tx.oncomplete = () => (db.close(), res())
        }
      }),
    [`${doc.id}:${doc.pages[0].id}`],
  )
  await page.evaluate(() => localStorage.setItem('orbit-native-editor', 'on'))
  await page.goto('/#/documents')
  await page.getByRole('button', { name: `Open ${doc.title}` }).first().click()
  type Extra = { snaps?: Record<string, { png: string; x: number; y: number; w: number; h: number }>; links?: Record<string, Array<{ pageId?: string; url?: string }>> }
  const extras = () => page.evaluate(() => ((window as unknown as { __nativeExtras?: unknown[] }).__nativeExtras ?? []) as Extra[])
  await expect.poll(async () => (await extras()).some((e) => e.snaps?.card0000001), { timeout: 15000 }).toBe(true)
  const snap = (await extras()).find((e) => e.snaps?.card0000001)!.snaps!.card0000001
  // text boxes are drawn by the native editor itself: no picture for them
  expect((await extras()).some((e) => e.snaps?.text0000001)).toBe(false)
  // placed where the item is, a real PNG, sharp (3× pixels)
  expect(snap.x).toBeLessThanOrEqual(60)
  expect(snap.x + snap.w).toBeGreaterThanOrEqual(280)
  expect(snap.png.length).toBeGreaterThan(1000)
  const size = await page.evaluate((b64) => new Promise<number[]>((res) => { const i = new Image(); i.onload = () => res([i.naturalWidth, i.naturalHeight]); i.src = 'data:image/png;base64,' + b64 }), snap.png)
  expect(size[0]).toBeGreaterThanOrEqual(snap.w * 3 - 2)
  // the planner's own links (internal pages) are passed on with the target page
  await expect.poll(async () => (await extras()).some((e) => e.links && Object.values(e.links).some((l) => l.some((x) => x.pageId))), { timeout: 15000 }).toBe(true)
})

test('native editor: pictures, stickers, cards and widgets use the web pickers and come back as items', async ({ page }) => {
  await page.setViewportSize({ width: 1180, height: 820 })
  await installMock(page)
  await freshApp(page, '/documents')
  await importPlanner(page)
  const doc = (await table<Doc>(page, 'documents'))[0]
  await page.evaluate(() => localStorage.setItem('orbit-native-editor', 'on'))
  await page.goto('/#/documents')
  await page.getByRole('button', { name: `Open ${doc.title}` }).first().click()
  await expect.poll(() => page.evaluate(() => !!(window as unknown as { __nativeRequest?: unknown }).__nativeRequest)).toBe(true)
  const owner = `${doc.id}:${doc.pages[0].id}`
  const ask = (kind: string) => page.evaluate(([kind, owner]) => (window as unknown as { __nativeRequest: (j: string) => void }).__nativeRequest(JSON.stringify({ kind, ownerId: owner, x: 300, y: 400, pageWidth: 612 })), [kind, owner])
  const resumed = () => page.evaluate(() => (window as unknown as { __nativeResumed: Array<{ objects: Array<{ type: string; ownerId: string; x: number; y: number; width: number; height: number; data: Record<string, unknown> }> }> }).__nativeResumed)

  // a widget goes straight back, centred where asked, and is stored
  await ask('calendar')
  await expect.poll(async () => (await resumed()).length).toBe(1)
  const cal = (await resumed())[0].objects[0]
  expect(cal).toMatchObject({ type: 'calendar', ownerId: owner })
  expect(cal.x + cal.width / 2).toBeCloseTo(300, 0)
  await expect.poll(async () => (await table<Obj>(page, 'canvasObjects')).filter((o) => o.type === 'calendar').length).toBe(1)

  // a task card: the web task picker opens; "New" makes the task and its card
  await ask('task')
  await expect(page.getByTestId('native-picker')).toBeVisible()
  await expect(page.getByRole('dialog')).toContainText('Choose a task')
  await page.getByRole('dialog').getByRole('button', { name: 'Close' }).click()
  await expect.poll(async () => (await resumed()).length).toBe(2)
  expect((await resumed())[1].objects).toEqual([]) // cancelled: nothing added

  // stickers: the sticker panel opens
  await ask('sticker')
  await expect(page.getByTestId('native-picker')).toHaveAttribute('data-kind', 'sticker')
})

test('native editor: its record / play buttons drive the web recorder; the recordings list comes back', async ({ page }) => {
  await page.setViewportSize({ width: 1180, height: 820 })
  await installMock(page)
  await freshApp(page, '/documents')
  await importPlanner(page)
  const doc = (await table<Doc>(page, 'documents'))[0]
  // a recording of this document
  await page.evaluate(
    ([key]) =>
      new Promise<void>((res) => {
        const req = indexedDB.open('orbit')
        req.onsuccess = () => {
          const db = req.result
          const now = new Date().toISOString()
          const tx = db.transaction('recordings', 'readwrite')
          tx.objectStore('recordings').put({ id: 'rec00000001', ownerKey: key, fileId: 'nofile', title: 'Lecture', startedAt: Date.now() - 60000, durationMs: 30000, createdAt: now, updatedAt: now })
          tx.oncomplete = () => (db.close(), res())
        }
      }),
    [doc.id],
  )
  await page.evaluate(() => localStorage.setItem('orbit-native-editor', 'on'))
  await page.goto('/#/documents')
  await page.getByRole('button', { name: `Open ${doc.title}` }).first().click()
  await expect.poll(() => page.evaluate(() => !!(window as unknown as { __orbitNativeEditorMock: { command?: unknown } }).__orbitNativeEditorMock.command)).toBe(true)
  await page.evaluate(() => (window as unknown as { __orbitNativeEditorMock: { command: (j: string) => void } }).__orbitNativeEditorMock.command(JSON.stringify({ cmd: 'recordings' })))
  type Extra = { recordings?: Array<{ id: string; title: string }> }
  await expect
    .poll(async () => ((await page.evaluate(() => (window as unknown as { __nativeExtras?: unknown[] }).__nativeExtras ?? [])) as Extra[]).find((e) => e.recordings)?.recordings?.map((r) => r.title))
    .toEqual(['Lecture'])
})

test('native editor: page options (add, duplicate with its items, flag, move, delete) and PDF search run through the web app', async ({ page }) => {
  await page.setViewportSize({ width: 1180, height: 820 })
  await installMock(page)
  await freshApp(page, '/documents')
  await importPlanner(page)
  const doc = (await table<Doc>(page, 'documents'))[0]
  await page.evaluate(() => localStorage.setItem('orbit-native-editor', 'on'))
  await page.goto('/#/documents')
  await page.getByRole('button', { name: `Open ${doc.title}` }).first().click()
  await expect.poll(() => page.evaluate(() => !!(window as unknown as { __orbitNativeEditorMock: { command?: unknown } }).__orbitNativeEditorMock.command)).toBe(true)
  const cmd = (c: Record<string, unknown>) => page.evaluate((j) => (window as unknown as { __orbitNativeEditorMock: { command: (j: string) => void } }).__orbitNativeEditorMock.command(j), JSON.stringify(c))
  type Extra = { pages?: Array<{ id: string; kind: string; template?: string; flagged?: boolean }>; focus?: string; objects?: unknown[]; search?: { hits: Array<{ pageId: string }> } }
  const extras = () => page.evaluate(() => ((window as unknown as { __nativeExtras?: unknown[] }).__nativeExtras ?? []) as unknown[]) as Promise<Extra[]>
  const lastPages = async () => (await extras()).filter((e) => e.pages).pop()
  const n = doc.pages.length

  await cmd({ cmd: 'page-add', pageId: doc.pages[0].id, template: 'grid' })
  await expect.poll(async () => (await lastPages())?.pages?.length).toBe(n + 1)
  const added = (await lastPages())!
  expect(added.pages![1]).toMatchObject({ kind: 'template', template: 'grid' })
  expect(added.focus).toBe(added.pages![1].id)
  expect((await table<Doc>(page, 'documents'))[0].pages).toHaveLength(n + 1)

  // a page with an item: its copy carries a copy of the item
  await page.evaluate(
    ([owner]) =>
      new Promise<void>((res) => {
        const req = indexedDB.open('orbit')
        req.onsuccess = () => {
          const db = req.result
          const now = new Date().toISOString()
          const tx = db.transaction('canvasObjects', 'readwrite')
          tx.objectStore('canvasObjects').put({ id: 'strokeA0001', ownerId: owner, type: 'stroke', x: 1, y: 1, width: 10, height: 10, rotation: 0, z: 1, locked: false, data: { tool: 'pen', color: '#000', size: 2, opacity: 1, points: [0, 0, 0.5, 5, 5, 0.5], pressure: true }, createdAt: now, updatedAt: now })
          tx.oncomplete = () => (db.close(), res())
        }
      }),
    [`${doc.id}:${doc.pages[0].id}`],
  )
  await cmd({ cmd: 'page-duplicate', pageId: doc.pages[0].id })
  await expect.poll(async () => (await lastPages())?.pages?.length).toBe(n + 2)
  expect((await lastPages())!.objects).toHaveLength(1)
  await expect.poll(async () => (await table<Obj>(page, 'canvasObjects')).filter((o) => o.type === 'stroke').length).toBe(2)

  await cmd({ cmd: 'page-flag', pageId: doc.pages[0].id })
  await expect.poll(async () => (await table<Doc & { pages: Array<{ id: string; flagged?: boolean }> }>(page, 'documents'))[0].pages[0].flagged).toBe(true)
  await cmd({ cmd: 'page-move', pageId: doc.pages[0].id, to: 2 })
  await expect.poll(async () => (await table<Doc>(page, 'documents'))[0].pages[2].id).toBe(doc.pages[0].id)
  await cmd({ cmd: 'page-delete', pageId: added.pages![1].id })
  await expect.poll(async () => (await table<Doc>(page, 'documents'))[0].pages.length).toBe(n + 1)

  // search the PDF's text
  await cmd({ cmd: 'search', q: 'Planner' })
  await expect.poll(async () => (await extras()).find((e) => e.search)?.search?.hits.length ?? 0).toBeGreaterThan(0)
})

test('native editor (beta): add several pages at the end, export PDF / PNG and render pages for Present', async ({ page }) => {
  await page.setViewportSize({ width: 1180, height: 820 })
  await installMock(page)
  await freshApp(page, '/documents')
  await importPlanner(page)
  const doc = (await table<Doc>(page, 'documents'))[0]
  await page.evaluate(() => localStorage.setItem('orbit-native-editor', 'on'))
  await page.goto('/#/documents')
  await page.getByRole('button', { name: `Open ${doc.title}` }).first().click()
  await expect.poll(() => page.evaluate(() => !!(window as unknown as { __orbitNativeEditorMock: { command?: unknown } }).__orbitNativeEditorMock.command)).toBe(true)
  const cmd = (c: Record<string, unknown>) => page.evaluate((j) => (window as unknown as { __orbitNativeEditorMock: { command: (j: string) => void } }).__orbitNativeEditorMock.command(j), JSON.stringify(c))
  type Extra = { pages?: Array<{ id: string; kind: string; template?: string; width: number; height: number }>; exported?: { name?: string; mime?: string; b64?: string; error?: string }; rendered?: { pageId: string; png: string } }
  const extras = () => page.evaluate(() => ((window as unknown as { __nativeExtras?: unknown[] }).__nativeExtras ?? []) as unknown[]) as Promise<Extra[]>
  const n = doc.pages.length

  await cmd({ cmd: 'page-add', pageId: doc.pages[0].id, template: 'dotted', where: 'end', count: 3, size: 'a5', landscape: true })
  await expect.poll(async () => (await extras()).filter((e) => e.pages).pop()?.pages?.length).toBe(n + 3)
  const pages = (await extras()).filter((e) => e.pages).pop()!.pages!
  expect(pages[n]).toMatchObject({ kind: 'template', template: 'dotted' })
  expect(Math.round(pages[n + 2].width)).toBe(595)
  expect(Math.round(pages[n + 2].height)).toBe(420)
  // "same as this" on a PDF page: a clean copy of the PDF background
  await cmd({ cmd: 'page-add', pageId: doc.pages[0].id, template: 'same', where: 'before', count: 1 })
  await expect.poll(async () => (await extras()).filter((e) => e.pages).pop()?.pages?.length).toBe(n + 4)
  expect((await extras()).filter((e) => e.pages).pop()!.pages![0]).toMatchObject({ kind: 'pdf', index: 0 })

  await cmd({ cmd: 'export', pageIds: [doc.pages[0].id], format: 'pdf', mode: 'vector', annotations: true, background: true })
  await expect.poll(async () => (await extras()).find((e) => e.exported)?.exported?.mime, { timeout: 20000 }).toBe('application/pdf')
  const pdf = (await extras()).find((e) => e.exported)!.exported!
  expect(pdf.name).toContain('(p. 2)')
  expect(Buffer.from(pdf.b64!, 'base64').subarray(0, 5).toString()).toBe('%PDF-')

  await cmd({ cmd: 'export', pageIds: [pages[n].id, pages[n + 1].id], format: 'png', mode: 'vector', annotations: true, background: true })
  await expect.poll(async () => (await extras()).filter((e) => e.exported).length, { timeout: 20000 }).toBe(2)
  expect((await extras()).filter((e) => e.exported)[1].exported!.mime).toBe('application/zip')

  await cmd({ cmd: 'render-page', pageId: doc.pages[0].id, scale: 1, annotations: true, background: true })
  await expect.poll(async () => (await extras()).find((e) => e.rendered)?.rendered?.pageId, { timeout: 20000 }).toBe(doc.pages[0].id)
})

test('native editor (beta): removing pages can be undone; pages copy and paste', async ({ page }) => {
  await page.setViewportSize({ width: 1180, height: 820 })
  await installMock(page)
  await freshApp(page, '/documents')
  await importPlanner(page)
  const doc = (await table<Doc>(page, 'documents'))[0]
  await page.evaluate(() => localStorage.setItem('orbit-native-editor', 'on'))
  await page.goto('/#/documents')
  await page.getByRole('button', { name: `Open ${doc.title}` }).first().click()
  await expect.poll(() => page.evaluate(() => !!(window as unknown as { __orbitNativeEditorMock: { command?: unknown } }).__orbitNativeEditorMock.command)).toBe(true)
  const cmd = (c: Record<string, unknown>) => page.evaluate((j) => (window as unknown as { __orbitNativeEditorMock: { command: (j: string) => void } }).__orbitNativeEditorMock.command(j), JSON.stringify(c))
  type Extra = { pages?: Array<{ id: string }>; removed?: { token: string; count: number }; pageClip?: number; pasted?: number }
  const extras = () => page.evaluate(() => ((window as unknown as { __nativeExtras?: unknown[] }).__nativeExtras ?? []) as unknown[]) as Promise<Extra[]>
  const n = doc.pages.length
  const docPages = async () => (await table<Doc>(page, 'documents'))[0].pages.map((p) => p.id)

  await cmd({ cmd: 'pages-delete', pageIds: [doc.pages[1].id, doc.pages[2].id] })
  await expect.poll(async () => (await extras()).find((e) => e.removed)?.removed?.count).toBe(2)
  await expect.poll(docPages).toHaveLength(n - 2)
  const token = (await extras()).find((e) => e.removed)!.removed!.token
  await cmd({ cmd: 'pages-restore', token })
  await expect.poll(docPages).toEqual(doc.pages.map((p) => p.id))
  await cmd({ cmd: 'pages-redelete', token })
  await expect.poll(docPages).toHaveLength(n - 2)
  await cmd({ cmd: 'pages-restore', token })
  await expect.poll(docPages).toHaveLength(n)

  await cmd({ cmd: 'pages-copy', pageIds: [doc.pages[0].id] })
  await expect.poll(async () => (await extras()).find((e) => e.pageClip)?.pageClip).toBe(1)
  await cmd({ cmd: 'pages-paste', pageId: doc.pages[n - 1].id })
  await expect.poll(async () => (await extras()).find((e) => e.pasted)?.pasted).toBe(1)
  await expect.poll(docPages).toHaveLength(n + 1)
})

test('native editor (beta): stickers, My stickers, picture files and replace storage go through the web app', async ({ page }) => {
  await page.setViewportSize({ width: 1180, height: 820 })
  await installMock(page)
  await freshApp(page, '/documents')
  await importPlanner(page)
  const doc = (await table<Doc>(page, 'documents'))[0]
  await page.evaluate(() => localStorage.setItem('orbit-native-editor', 'on'))
  await page.goto('/#/documents')
  await page.getByRole('button', { name: `Open ${doc.title}` }).first().click()
  await expect.poll(() => page.evaluate(() => !!(window as unknown as { __orbitNativeEditorMock: { command?: unknown } }).__orbitNativeEditorMock.command)).toBe(true)
  const cmd = (c: Record<string, unknown>) => page.evaluate((j) => (window as unknown as { __orbitNativeEditorMock: { command: (j: string) => void } }).__orbitNativeEditorMock.command(j), JSON.stringify(c))
  type Extra = {
    stickerPacks?: Array<{ id: string; items: Array<{ id: string; thumb: string; emoji?: string }> }>
    added?: Array<{ id: string; type: string; data: { fileId: string } }>
    stickers?: Array<{ id: string; fileId: string }>
    imageFile?: { fileId: string; b64: string; type: string }
    stored?: { reqId: string; fileId: string; width: number }
    toast?: string
  }
  const extras = () => page.evaluate(() => ((window as unknown as { __nativeExtras?: unknown[] }).__nativeExtras ?? []) as unknown[]) as Promise<Extra[]>
  const owner = `${doc.id}:${doc.pages[0].id}`

  await cmd({ cmd: 'sticker-packs' })
  await expect.poll(async () => (await extras()).find((e) => e.stickerPacks)?.stickerPacks?.length ?? 0, { timeout: 20000 }).toBeGreaterThan(2)
  const packs = (await extras()).find((e) => e.stickerPacks)!.stickerPacks!
  const svgSticker = packs[0].items[0]
  expect(svgSticker.thumb.length).toBeGreaterThan(100)

  await cmd({ cmd: 'place-sticker', builtin: svgSticker.id, ownerId: owner, x: 200, y: 200 })
  await expect.poll(async () => (await extras()).find((e) => e.added)?.added?.[0]?.type).toBe('image')
  const fileId = (await extras()).find((e) => e.added)!.added![0].data.fileId

  await cmd({ cmd: 'save-sticker', fileId })
  await expect.poll(async () => (await extras()).find((e) => e.toast)?.toast).toBe('Saved to My stickers')
  await cmd({ cmd: 'list-stickers' })
  await expect.poll(async () => (await extras()).filter((e) => e.stickers).pop()?.stickers?.length).toBe(1)

  await cmd({ cmd: 'image-file', fileId })
  await expect.poll(async () => (await extras()).find((e) => e.imageFile)?.imageFile?.type).toBe('image/png')

  // a 1×1 PNG stored for Replace
  const png = 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII='
  await cmd({ cmd: 'store-file', reqId: 'r1', data: png, name: 'x.png', type: 'image/png' })
  await expect.poll(async () => (await extras()).find((e) => e.stored)?.stored?.reqId).toBe('r1')
  expect((await extras()).find((e) => e.stored)!.stored!.width).toBe(1)
})

test('native editor (beta): Focus page and Café run through the web timer; café art comes back as pictures', async ({ page }) => {
  await page.setViewportSize({ width: 1180, height: 820 })
  await installMock(page)
  await freshApp(page, '/documents')
  await importPlanner(page)
  const doc = (await table<Doc>(page, 'documents'))[0]
  await page.evaluate(() => localStorage.setItem('orbit-native-editor', 'on'))
  await page.goto('/#/documents')
  await page.getByRole('button', { name: `Open ${doc.title}` }).first().click()
  await expect.poll(() => page.evaluate(() => !!(window as unknown as { __orbitNativeEditorMock: { command?: unknown } }).__orbitNativeEditorMock.command)).toBe(true)
  const cmd = (c: Record<string, unknown>) => page.evaluate((j) => (window as unknown as { __orbitNativeEditorMock: { command: (j: string) => void } }).__orbitNativeEditorMock.command(j), JSON.stringify(c))
  type Extra = { focus?: { status: string; mode: string; prefs: { preset: string }; cafe: { drink: string } | null }; cafeRoom?: { room: string; people: string }; cafeCup?: { key: string; png: string } }
  const extras = () => page.evaluate(() => ((window as unknown as { __nativeExtras?: unknown[] }).__nativeExtras ?? []) as unknown[]) as Promise<Extra[]>
  const lastFocus = async () => (await extras()).filter((e) => e.focus).pop()?.focus

  await cmd({ cmd: 'focus', action: 'preset', preset: '50/10' })
  await expect.poll(async () => (await lastFocus())?.prefs.preset).toBe('50/10')
  await cmd({ cmd: 'focus', action: 'start' })
  await expect.poll(async () => (await lastFocus())?.status).toBe('running')
  await cmd({ cmd: 'focus', action: 'pause' })
  await expect.poll(async () => (await lastFocus())?.status).toBe('paused')
  await cmd({ cmd: 'focus', action: 'reset' })
  await expect.poll(async () => (await lastFocus())?.status).toBe('idle')

  await cmd({ cmd: 'cafe', action: 'start', drink: 'latte', size: 'tall', name: 'Pon', intent: 'read', taskId: '' })
  await expect.poll(async () => (await lastFocus())?.cafe?.drink).toBe('latte')
  await expect.poll(async () => (await lastFocus())?.status).toBe('running')
  await cmd({ cmd: 'cafe', action: 'room', w: 600, h: 400 })
  await expect.poll(async () => ((await extras()).find((e) => e.cafeRoom)?.cafeRoom?.room.length ?? 0) > 1000, { timeout: 15000 }).toBe(true)
  await cmd({ cmd: 'cafe', action: 'cup', drink: 'latte', fill: 0.5, name: 'Pon', cupSize: 150, key: 'k1' })
  await expect.poll(async () => ((await extras()).find((e) => e.cafeCup)?.cafeCup?.png.length ?? 0) > 500, { timeout: 15000 }).toBe(true)
  await cmd({ cmd: 'focus', action: 'reset' })
})

test('native editor (beta): desk pets get their picture frames from the web drawings', async ({ page }) => {
  await page.setViewportSize({ width: 1180, height: 820 })
  await installMock(page)
  await freshApp(page, '/documents')
  await importPlanner(page)
  const doc = (await table<Doc>(page, 'documents'))[0]
  await page.evaluate(() => localStorage.setItem('orbit-native-editor', 'on'))
  await page.goto('/#/documents')
  await page.getByRole('button', { name: `Open ${doc.title}` }).first().click()
  await expect.poll(() => page.evaluate(() => !!(window as unknown as { __orbitNativeEditorMock: { command?: unknown } }).__orbitNativeEditorMock.command)).toBe(true)
  await page.evaluate((j) => (window as unknown as { __orbitNativeEditorMock: { command: (j: string) => void } }).__orbitNativeEditorMock.command(j), JSON.stringify({ cmd: 'pet-frames', kind: 'goose' }))
  type Extra = { petFrames?: { kind: string; sets: Record<string, string[]>; w: number } }
  await expect
    .poll(async () => {
      const e = (await page.evaluate(() => ((window as unknown as { __nativeExtras?: unknown[] }).__nativeExtras ?? []) as unknown[])) as Extra[]
      const f = e.find((x) => x.petFrames)?.petFrames
      return f ? `${f.kind}:${Object.keys(f.sets).length}:${f.sets.walk.length}:${f.sets.walk[0].length > 500}` : ''
    }, { timeout: 20000 })
    .toBe('goose:6:6:true')
})
