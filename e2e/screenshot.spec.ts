import { expect, test, type Page } from '@playwright/test'
import { drawLocal, freshApp, installPointer, table, waitSaved } from './helpers'

type W = { __toClient: (a: number, b: number, c: number) => number[]; __ptr: (a: string, b: number, c: number[][]) => void }

async function board(page: Page) {
  await freshApp(page, '/workspace')
  await page.getByRole('button', { name: 'New board' }).first().click()
  await expect(page.getByTestId('editor')).toHaveAttribute('data-ready', 'true')
  await page.waitForTimeout(400)
  await installPointer(page)
  await page.keyboard.press('p')
  await drawLocal(page, 0, [-150, 100], [150, 100])
  await drawLocal(page, 0, [-150, 160], [150, 200])
  await waitSaved(page)
}

const previewSize = (page: Page) =>
  page.getByTestId('screenshot-preview').evaluate(async (img: HTMLImageElement) => {
    await img.decode()
    // read the picture: size and how many pixels are see-through (lasso cuts the corners away)
    const c = document.createElement('canvas')
    c.width = img.naturalWidth
    c.height = img.naturalHeight
    const g = c.getContext('2d')!
    g.drawImage(img, 0, 0)
    const d = g.getImageData(0, 0, c.width, c.height).data
    let clear = 0
    let dark = 0
    for (let i = 0; i < d.length; i += 4) {
      if (d[i + 3] < 10) clear++
      else if (d[i] < 100) dark++
    }
    return { w: c.width, h: c.height, clear: clear / (d.length / 4), dark }
  })

test('lasso screenshot: cut to the lasso shape, includes the ink; paste into page; add to a typed note', async ({ page }) => {
  await board(page)
  await page.keyboard.press('l')
  const loop: number[][] = []
  for (let i = 0; i <= 40; i++) {
    const a = (i / 40) * Math.PI * 2
    loop.push(await page.evaluate(([px, py]) => (window as unknown as W).__toClient(0, px, py), [Math.cos(a) * 240, 150 + Math.sin(a) * 110] as const))
  }
  await page.evaluate((pts) => (window as unknown as W).__ptr('pen', 5, pts), loop)
  await expect(page.getByText('2 selected')).toBeVisible()
  await page.getByTestId('screenshot-area').click()
  await expect(page.getByTestId('screenshot-preview')).toBeVisible()
  const pic = await previewSize(page)
  expect(pic.w).toBeGreaterThan(400)
  expect(pic.dark).toBeGreaterThan(200) // the ink is in it
  expect(pic.clear).toBeGreaterThan(0.1) // an ellipse leaves the corners see-through
  // paste into page
  await page.getByRole('button', { name: 'Paste into page' }).click()
  await expect.poll(async () => (await table<{ type: string }>(page, 'canvasObjects')).filter((o) => o.type === 'image').length).toBe(1)
  await expect(page.getByText('1 selected')).toBeVisible()

  // again → a new typed note
  await page.keyboard.press('l')
  await page.evaluate((pts) => (window as unknown as W).__ptr('pen', 5, pts), loop)
  await page.getByTestId('screenshot-area').click()
  await page.getByRole('button', { name: 'Add to typed note' }).click()
  await page.getByRole('button', { name: 'New note' }).click()
  await expect(page.getByText('Saved as a new note')).toBeVisible()
  const notes = await table<{ id: string; html: string }>(page, 'notes')
  expect(notes).toHaveLength(1)
  expect(notes[0].html).toContain('data-file-id')
  await page.getByRole('button', { name: 'Open' }).click()
  await expect(page.getByTestId('note-image').locator('img')).toBeVisible()
})

test('box screenshot of an empty area: Screenshot is offered with nothing selected; Copy', async ({ page, context }) => {
  await context.grantPermissions(['clipboard-read', 'clipboard-write'])
  await board(page)
  await page.keyboard.press('v')
  const [x0, y0] = await page.evaluate(() => (window as unknown as W).__toClient(0, -120, 260))
  const [x1, y1] = await page.evaluate(() => (window as unknown as W).__toClient(0, 120, 360))
  await page.mouse.move(x0, y0)
  await page.mouse.down()
  await page.mouse.move(x1, y1, { steps: 8 })
  await page.mouse.up()
  await expect(page.getByTestId('screenshot-area')).toBeVisible()
  await expect(page.getByText(/selected/)).toHaveCount(0)
  await page.getByTestId('screenshot-area').click()
  const pic = await previewSize(page)
  expect(pic.clear).toBe(0) // a box is a full rectangle
  expect(Math.abs(pic.w / pic.h - 2.4)).toBeLessThan(0.15)
  await page.getByRole('button', { name: 'Copy' }).click()
  await expect(page.getByText('Screenshot copied')).toBeVisible()
  const types = await page.evaluate(async () => (await navigator.clipboard.read()).flatMap((i) => i.types))
  expect(types).toContain('image/png')
})

test('screenshot of PDF text with nothing on it captures the PDF page', async ({ page }) => {
  await freshApp(page, '/documents')
  await page.getByTestId('import-pdf').click()
  const fc = page.waitForEvent('filechooser')
  await page.getByTestId('choose-pdf').click()
  await (await fc).setFiles('e2e/fixtures/planner.pdf')
  await page.getByTestId('import-confirm').click()
  await expect(page.getByTestId('editor')).toHaveAttribute('data-ready', 'true')
  await page.waitForTimeout(1200)
  await installPointer(page)
  await page.keyboard.press('l')
  const loop: number[][] = []
  for (let i = 0; i <= 40; i++) {
    const a = (i / 40) * Math.PI * 2
    loop.push(await page.evaluate(([px, py]) => (window as unknown as W).__toClient(0, px, py), [300 + Math.cos(a) * 260, 160 + Math.sin(a) * 120] as const))
  }
  await page.evaluate((pts) => (window as unknown as W).__ptr('pen', 5, pts), loop)
  await page.getByTestId('screenshot-area').click()
  const img = page.getByTestId('screenshot-preview')
  await expect(img).toBeVisible()
  // the picture has the page's content (not just blank paper)
  const inked = await img.evaluate(async (el: HTMLImageElement) => {
    await el.decode()
    const c = document.createElement('canvas')
    c.width = el.naturalWidth
    c.height = el.naturalHeight
    const g = c.getContext('2d')!
    g.drawImage(el, 0, 0)
    const d = g.getImageData(0, 0, c.width, c.height).data
    let n = 0
    for (let i = 0; i < d.length; i += 4) if (d[i + 3] > 200 && d[i] + d[i + 1] + d[i + 2] < 600) n++
    return n
  })
  expect(inked).toBeGreaterThan(100)
})
