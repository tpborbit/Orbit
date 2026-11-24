import { test, expect, type Page } from '@playwright/test'
import { collectErrors, freshApp } from './helpers'

const getNotes = (page: Page) =>
  page.evaluate(
    () =>
      new Promise<Array<Record<string, unknown>>>((res) => {
        const r = indexedDB.open('orbit')
        r.onsuccess = () => {
          const q = r.result.transaction('notes').objectStore('notes').getAll()
          q.onsuccess = () => res(q.result)
        }
      }),
  )

async function draw(page: Page, testid: string, pts: Array<[number, number]>, nth = 0) {
  const box = (await page.getByTestId(testid).nth(nth).boundingBox())!
  await page.mouse.move(box.x + pts[0][0], box.y + pts[0][1])
  await page.mouse.down()
  for (const [x, y] of pts.slice(1)) await page.mouse.move(box.x + x, box.y + y, { steps: 4 })
  await page.mouse.up()
}

test('type a note like iPad Notes: title line, checklist, table, saved', async ({ page }) => {
  const errors = await collectErrors(page)
  await freshApp(page, '/documents?tab=notes')
  await page.getByLabel('New note').click()
  const ed = page.getByTestId('note-editor')
  await expect(ed).toBeFocused()
  await page.keyboard.type('Shopping list')
  await page.keyboard.press('Enter')
  await page.keyboard.type('Things for the week')
  await page.keyboard.press('Enter')
  await page.getByTestId('note-checklist').click()
  await page.keyboard.type('Milk')
  await page.keyboard.press('Enter')
  await page.keyboard.type('Eggs')
  await expect(ed.locator('h1')).toHaveText('Shopping list')
  await expect(ed.locator('ul[data-type=taskList] li')).toHaveCount(2)
  // tick the first item
  await ed.locator('ul[data-type=taskList] li').first().locator('input[type=checkbox]').check()
  await expect(ed.locator('li[data-checked=true]')).toHaveCount(1)
  await page.keyboard.press('Control+b')
  await page.keyboard.type(' bold')
  await page.getByTestId('note-table').click()
  await expect(ed.locator('table td')).toHaveCount(9)

  await expect.poll(async () => (await getNotes(page))[0]?.title).toBe('Shopping list')
  const n = (await getNotes(page))[0]
  expect(n.body).toContain('Things for the week')
  expect(n.body).toContain('☑ Milk')
  expect(String(n.html)).toContain('<strong>')
  // list shows the title under Today
  await expect(page.getByTestId('note-group').first()).toContainText('Today')
  await expect(page.getByTestId('note-group').first()).toContainText('Shopping list')
  await page.reload()
  await expect(page.getByTestId('note-editor').locator('li[data-checked=true] > div')).toHaveText('Milk')
  expect(errors).toEqual([])
})

test('write anywhere with Markup and in a drawing box; undo; persists', async ({ page }) => {
  const errors = await collectErrors(page)
  await freshApp(page, '/documents?tab=notes')
  await page.getByLabel('New note').click()
  await expect(page.getByTestId('note-editor')).toBeFocused()
  await page.keyboard.type('Ink note')
  await page.getByTestId('note-markup').click()
  await expect(page.getByTestId('note-ink-bar')).toBeVisible()
  // over the text
  await draw(page, 'note-ink', [[20, 20], [80, 40], [140, 25], [200, 60]])
  await expect(page.getByTestId('note-ink').locator('path')).toHaveCount(1)
  await expect.poll(async () => ((await getNotes(page))[0]?.ink as unknown[] | undefined)?.length).toBe(1)
  // undo removes the ink, redo brings it back
  await page.getByTestId('note-ink-bar').getByLabel('Undo').click()
  await expect(page.getByTestId('note-ink').locator('path')).toHaveCount(0)
  await page.getByTestId('note-ink-bar').getByLabel('Redo').click()
  await expect(page.getByTestId('note-ink').locator('path')).toHaveCount(1)

  // a drawing box between paragraphs
  await page.getByTestId('note-add-drawing').click()
  await expect(page.getByTestId('note-drawing')).toHaveCount(1)
  await draw(page, 'note-drawing', [[30, 30], [90, 120], [160, 60]])
  await expect(page.getByTestId('note-drawing').locator('path')).toHaveCount(1)
  // the box's stroke isn't also drawn on the page
  await expect(page.getByTestId('note-ink').locator('path')).toHaveCount(1)
  // eraser
  await page.getByTestId('note-ink-bar').getByLabel('Eraser').click()
  await draw(page, 'note-drawing', [[20, 80], [200, 80]])
  await expect(page.getByTestId('note-drawing').locator('path')).toHaveCount(0)
  await page.getByTestId('note-ink-bar').getByLabel('Undo').click()
  await expect(page.getByTestId('note-drawing').locator('path')).toHaveCount(1)

  await page.getByTestId('note-ink-bar').getByRole('button', { name: 'Done' }).click()
  await expect.poll(async () => String((await getNotes(page))[0]?.html)).toContain('data-type="drawing"')
  await page.waitForTimeout(500)
  await page.reload()
  await expect(page.getByTestId('note-ink').locator('path')).toHaveCount(1)
  await expect(page.getByTestId('note-drawing').locator('path')).toHaveCount(1)
  // markup off: the ink layer doesn't steal taps from the text
  await expect(page.getByTestId('note-ink')).toHaveClass(/pointer-events-none/)
  expect(errors).toEqual([])
})

test('markup: lasso picks strokes → Delete; undo/redo stay on screen with a long palette', async ({ page }) => {
  await page.setViewportSize({ width: 820, height: 1180 })
  await freshApp(page, '/documents?tab=notes')
  await page.getByLabel('New note').click()
  await page.keyboard.type('Lasso note')
  await page.getByTestId('note-markup').click()
  await draw(page, 'note-ink', [[20, 20], [80, 40], [140, 25]])
  await draw(page, 'note-ink', [[30, 200], [90, 240], [160, 210]])
  await expect(page.getByTestId('note-ink').locator('path')).toHaveCount(2)
  // loop round the second stroke only
  await page.getByTestId('note-ink-bar').getByLabel('Lasso (select to delete)').click()
  await draw(page, 'note-ink', [[10, 180], [200, 180], [200, 270], [10, 270], [10, 182]])
  await expect(page.getByTestId('note-ink-selection')).toBeVisible()
  await page.getByRole('button', { name: 'Delete', exact: true }).click()
  await expect(page.getByTestId('note-ink').locator('path')).toHaveCount(1)
  await expect.poll(async () => (await getNotes(page)).map((n) => (n.ink as unknown[] | undefined)?.length ?? 0).sort().join()).toMatch(/(^|,)1$/)
  // undo brings it back; the buttons are inside the bar's visible area
  const bar = (await page.getByTestId('note-ink-bar').boundingBox())!
  for (const name of ['Undo', 'Redo', 'Done']) {
    const b = (await page.getByTestId('note-ink-bar').getByRole('button', { name, exact: true }).boundingBox())!
    expect(b.x + b.width).toBeLessThanOrEqual(bar.x + bar.width + 1)
  }
  await page.getByTestId('note-ink-bar').getByLabel('Undo').click()
  await expect(page.getByTestId('note-ink').locator('path')).toHaveCount(2)
})

test('older Markdown notes open converted, checkboxes become a checklist', async ({ page }) => {
  await freshApp(page, '/documents?tab=notes')
  await page.evaluate(
    () =>
      new Promise<void>((res) => {
        const r = indexedDB.open('orbit')
        r.onsuccess = () => {
          const now = new Date().toISOString()
          const t = r.result.transaction('notes', 'readwrite')
          t.objectStore('notes').put({ id: 'old1', title: 'Old note', body: '## Plan\n- [x] done thing\n- [ ] todo thing\n\n**bold** text', tags: [], taskIds: [], boardIds: [], documentIds: [], favorite: true, createdAt: now, updatedAt: now })
          t.oncomplete = () => res()
        }
      }),
  )
  await page.goto('/#/documents?tab=notes&note=old1')
  const ed = page.getByTestId('note-editor')
  await expect(ed.locator('h1')).toHaveText('Old note')
  await expect(ed.locator('h2')).toHaveText('Plan')
  await expect(ed.locator('li[data-checked=true] > div')).toHaveText('done thing')
  await expect(ed.locator('li[data-checked=false] > div')).toHaveText('todo thing')
  await expect(ed.locator('strong')).toHaveText('bold')
  await expect(page.getByTestId('note-group').first()).toContainText('Pinned')
})

