import { expect, test, type Page } from '@playwright/test'
import { collectErrors, freshApp, installPointer, table, waitSaved } from './helpers'

type Obj = { id: string; ownerId: string; type: string; createdAt: string; data: Record<string, unknown> }
type Doc = { id: string; title: string; folderId?: string; favorite: boolean; pages: Array<{ id: string }> }
type Task = { id: string; title: string; links?: Array<{ documentId: string; pageId?: string }> }
type Rec = { id: string; ownerKey: string; startedAt: number; durationMs: number }

const toClient = (page: Page, x: number, y: number) =>
  page.evaluate(([x, y]) => (window as unknown as { __toClient: (a: number, b: number, c: number) => number[] }).__toClient(0, x, y), [x, y] as const)

async function pen(page: Page, pts: Array<[number, number]>, holdMs = 0, type = 'pen') {
  const c: number[][] = []
  for (const [x, y] of pts) c.push(await toClient(page, x, y))
  await page.evaluate(([c, type]) => {
    const els = document.querySelectorAll('[data-testid=canvas] canvas')
    const el = els[els.length - 1]
    ;(window as unknown as { __el: Element; __c: number[] }).__el = el
    ;(window as unknown as { __c: number[] }).__c = (c as number[][])[(c as number[][]).length - 1]
    ;(c as number[][]).forEach(([x, y], i) => el.dispatchEvent(new PointerEvent(i ? 'pointermove' : 'pointerdown', { bubbles: true, pointerId: 61, pointerType: type as string, clientX: x, clientY: y, pressure: 0.5, buttons: 1 })))
  }, [c, type] as const)
  if (holdMs) await page.waitForTimeout(holdMs)
  await page.evaluate((type) => {
    const w = window as unknown as { __el: Element; __c: number[] }
    w.__el.dispatchEvent(new PointerEvent('pointerup', { bubbles: true, pointerId: 61, pointerType: type, clientX: w.__c[0], clientY: w.__c[1] }))
  }, type)
}

async function newBoard(page: Page) {
  await freshApp(page, '/workspace')
  await page.getByRole('button', { name: 'New board' }).first().click()
  await expect(page.getByTestId('editor')).toHaveAttribute('data-ready', 'true')
  await installPointer(page)
}

async function importPlanner(page: Page) {
  await page.goto('/#/documents')
  await page.getByTestId('import-pdf').click()
  const fc = page.waitForEvent('filechooser')
  await page.getByTestId('choose-pdf').click()
  await (await fc).setFiles('e2e/fixtures/planner.pdf')
  await page.getByTestId('import-confirm').click()
  await expect(page.getByTestId('editor')).toHaveAttribute('data-ready', 'true')
  await installPointer(page)
}

test('laser pointer draws a fading trail and saves nothing; new tools appear in an existing toolbar', async ({ page }) => {
  await newBoard(page)
  await expect(page.getByRole('button', { name: /^Laser pointer/ })).toBeVisible()
  await expect(page.getByTestId('record-button')).toBeVisible()
  await expect(page.getByTestId('image-button')).toBeVisible()
  await page.keyboard.press('k')
  await expect(page.getByTestId('canvas')).toHaveAttribute('data-tool', 'laser')
  const laserNodes = () => page.evaluate(() => (window as unknown as { __orbit: { editor: () => { stage: () => { find: (s: string) => unknown[] } } } }).__orbit.editor().stage().find('.laser').length)
  // watch the trail every frame (robust to slow machines where the stroke outlasts the fade)
  await page.evaluate(() => {
    const w = window as unknown as { __laserMax: number; __orbit: { editor: () => { stage: () => { find: (s: string) => unknown[] } } } }
    w.__laserMax = 0
    const tick = () => {
      w.__laserMax = Math.max(w.__laserMax, w.__orbit.editor().stage().find('.laser').length)
      requestAnimationFrame(tick)
    }
    tick()
  })
  await pen(page, [[-200, 100], [-100, 120], [0, 100], [100, 140]])
  const now = await laserNodes()
  await page.waitForTimeout(50)
  expect(Math.max(now, await page.evaluate(() => (window as unknown as { __laserMax: number }).__laserMax))).toBe(1)
  await expect.poll(laserNodes, { timeout: 4000 }).toBe(0) // faded away
  expect(await table(page, 'canvasObjects')).toHaveLength(0)

  // a finger doesn't draw the laser (it scrolls instead)
  const v0 = await page.evaluate(() => (window as unknown as { __orbit: { editor: () => { getViewport: () => { y: number } } } }).__orbit.editor().getViewport().y)
  await pen(page, [[-200, 100], [-200, 160], [-200, 220]], 0, 'touch')
  expect(await laserNodes()).toBe(0)
  const v1 = await page.evaluate(() => (window as unknown as { __orbit: { editor: () => { getViewport: () => { y: number } } } }).__orbit.editor().getViewport().y)
  expect(v1).not.toBe(v0)
})

test('laser "Stay": the trail remains while the Pencil keeps pointing, then fades together', async ({ page }) => {
  await newBoard(page)
  await page.keyboard.press('k')
  await page.getByRole('radio', { name: 'Stay' }).click()
  const segs = () =>
    page.evaluate(() => {
      const st = (window as unknown as { __orbit: { editor: () => { stage: () => { find: (s: string) => Array<{ getChildren: () => Array<{ getClassName: () => string; opacity: () => number }> }> } } } }).__orbit.editor().stage()
      const g = st.find('.laser')[0]
      return g ? g.getChildren().filter((c) => c.getClassName() === 'Line' && c.opacity() > 0.5).length : 0
    })
  await pen(page, [[-200, 100], [-150, 110], [-100, 100]])
  await page.waitForTimeout(900) // a Fade trail would be gone by now
  const first = await segs()
  expect(first).toBeGreaterThan(1)
  await pen(page, [[-200, 200], [-150, 210], [-100, 200]]) // tap again
  await page.waitForTimeout(900)
  expect(await segs()).toBeGreaterThan(first) // both strokes still showing
  await page.waitForTimeout(2200)
  expect(await segs()).toBe(0) // ~2 s after the last use it's gone
  expect(await table(page, 'canvasObjects')).toHaveLength(0)
})

test('highlighter: hold at the end of a stroke to straighten it', async ({ page }) => {
  await newBoard(page)
  await page.keyboard.press('i')
  const wobbly: Array<[number, number]> = Array.from({ length: 30 }, (_, i) => [-200 + i * 10, 200 + Math.sin(i) * 2])
  await pen(page, wobbly, 800)
  await waitSaved(page)
  const [o] = await table<Obj>(page, 'canvasObjects')
  expect(o.type).toBe('shape')
  expect(o.data.kind).toBe('line')
  expect(o.data.opacity).toBeLessThan(0.5) // stays see-through
})

test('zoom controls sit in the top row (with the header buttons), not under the toolbar', async ({ page }) => {
  for (const [w, h] of [[1180, 820], [820, 1180]]) {
    await page.setViewportSize({ width: w, height: h })
    await newBoard(page)
    const z = (await page.getByTestId('zoom-controls').boundingBox())!
    const tb = (await page.getByTestId('main-toolbar').boundingBox())!
    expect(z.y + z.height).toBeLessThanOrEqual(tb.y + 1) // above the toolbar
    expect(z.x + z.width).toBeLessThanOrEqual(w) // fully on screen
    expect(z.x).toBeGreaterThan(w / 2)
  }
})

test('library: select several documents → favourite, move to a folder, link to a task, delete', async ({ page }) => {
  await freshApp(page, '/documents')
  for (const t of ['Bio', 'Chem', 'Physics']) {
    await page.getByRole('button', { name: 'New notebook' }).first().click()
    await page.getByPlaceholder('Title', { exact: true }).fill(t)
    await page.getByRole('button', { name: 'Create' }).click()
    await expect(page).toHaveURL(/#\/doc\//)
    await page.goto('/#/documents')
  }
  await page.getByTestId('new-folder').click()
  await page.getByLabel('Folder name').fill('Science')
  await page.getByLabel('Folder name').press('Enter')
  await page.getByTestId('select-docs').click()
  await page.getByRole('button', { name: 'Select Bio' }).click()
  await page.getByRole('button', { name: 'Select Chem' }).click()
  await expect(page.getByRole('heading', { name: '2 selected' })).toBeVisible()
  await page.getByRole('button', { name: 'Favourite', exact: true }).click()
  await expect.poll(async () => (await table<Doc>(page, 'documents')).filter((d) => d.favorite).length).toBe(2)
  // (favouriting ends the selection, as on the iPad)
  await page.getByTestId('select-docs').click()
  await page.getByRole('button', { name: 'Select Bio' }).click()
  await page.getByRole('button', { name: 'Select Chem' }).click()
  await page.getByRole('button', { name: 'Link to task' }).click()
  await page.getByRole('dialog').getByPlaceholder('Search').fill('Exam revision')
  await page.getByRole('dialog').getByRole('button', { name: 'New task' }).click()
  await expect.poll(async () => (await table<Task>(page, 'tasks'))[0]?.links?.length).toBe(2)
  // selection ended after linking; select again to move
  await page.getByTestId('select-docs').click()
  await page.getByRole('button', { name: 'Select Bio' }).click()
  await page.getByRole('button', { name: 'Select Chem' }).click()
  await page.getByTestId('shell-select-move').click()
  await page.getByTestId('folder-option').filter({ hasText: 'Science' }).click()
  await expect.poll(async () => (await table<Doc>(page, 'documents')).filter((d) => d.folderId).length).toBe(2)
  await page.getByTestId('select-docs').click()
  await page.getByRole('button', { name: 'Select Physics' }).click()
  await page.getByRole('button', { name: 'Move to Recycle Bin' }).click()
  await page.getByRole('dialog').getByRole('button', { name: 'Move to Recycle Bin' }).click()
  await expect.poll(async () => (await table<Doc>(page, 'documents')).length).toBe(2)
})

test('pages: select several → link to a task, copy, delete; Open tab lists opened documents', async ({ page }) => {
  await page.setViewportSize({ width: 1180, height: 820 })
  await freshApp(page, '/documents')
  await importPlanner(page)
  const doc = (await table<Doc>(page, 'documents'))[0]
  await page.getByTestId('select-pages').click()
  const thumbs = page.getByTestId('page-thumb')
  await thumbs.nth(1).getByRole('button').first().click()
  await thumbs.nth(3).getByRole('button').first().click()
  await page.getByRole('button', { name: 'Link selected pages to a task' }).click()
  await page.getByRole('dialog').getByPlaceholder('Search').fill('Read pages 2 and 4')
  await page.getByRole('dialog').getByRole('button', { name: 'New task' }).click()
  await expect.poll(async () => (await table<Task>(page, 'tasks'))[0]?.links).toEqual([
    { documentId: doc.id, pageId: doc.pages[1].id },
    { documentId: doc.id, pageId: doc.pages[3].id },
  ])
  // delete two pages at once
  await page.getByTestId('select-pages').click()
  await thumbs.nth(1).getByRole('button').first().click()
  await thumbs.nth(2).getByRole('button').first().click()
  await page.getByRole('button', { name: 'Delete selected pages' }).click()
  await page.getByRole('button', { name: 'Remove', exact: true }).click()
  await expect.poll(async () => (await table<Doc>(page, 'documents'))[0].pages.length).toBe(3)

  // the task opens its linked page
  await page.goto('/#/tasks')
  await page.getByRole('button', { name: /^No date/ }).click()
  await page.getByText('Read pages 2 and 4', { exact: true }).click()
  await page.getByRole('menuitem', { name: 'All details…' }).click()
  await expect(page.getByTestId('task-links')).toContainText('removed page') // page 2 was deleted
  await expect(page.getByTestId('task-links')).toContainText('page 2') // old page 4 is now page 2

  // Open documents: listed in the app sidebar and the editor's Open tab
  await expect(page.getByRole('complementary', { name: 'Primary' }).getByTestId('open-doc')).toHaveCount(1)
  await page.keyboard.press('Escape')
  await page.getByRole('complementary', { name: 'Primary' }).getByTestId('open-doc').getByRole('button').first().click()
  await expect(page.getByTestId('editor')).toHaveAttribute('data-ready', 'true')
  await page.getByTestId('side-tab-open').click()
  await expect(page.getByTestId('open-docs').getByTestId('open-doc')).toHaveCount(1)
})
