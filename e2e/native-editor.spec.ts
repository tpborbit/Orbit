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
      open(config: unknown, save: (j: string) => void, close: (r: unknown) => void) {
        w.__nativeOpened = { config }
        w.__nativeSave = save
        w.__nativeClose = close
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
