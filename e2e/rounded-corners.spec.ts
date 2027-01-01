import { expect, test } from '@playwright/test'
import { freshApp, installPointer, table, waitSaved } from './helpers'

type Obj = { type: string; x: number; y: number; width: number; height: number; data: { kind?: string; radius?: number; clipShape?: string; clipRound?: number; clip?: number[] } }

test('rectangle shape: corner roundness from the shape options and on a selected rectangle', async ({ page }) => {
  await freshApp(page, '/workspace')
  await page.getByRole('button', { name: 'New board' }).first().click()
  await expect(page.getByTestId('editor')).toHaveAttribute('data-ready', 'true')
  await installPointer(page)
  await page.keyboard.press('s')
  await page.getByRole('button', { name: 'Shape colours' }).click()
  await page.getByLabel('Rectangle corners').fill('30')
  await page.keyboard.press('Escape')
  const [ax, ay] = await page.evaluate(() => (window as unknown as { __toClient: (s: number, x: number, y: number) => number[] }).__toClient(0, -200, -100))
  await page.mouse.move(ax, ay)
  await page.mouse.down()
  await page.mouse.move(ax + 200, ay + 140, { steps: 6 })
  await page.mouse.up()
  await waitSaved(page)
  await expect.poll(async () => (await table<Obj>(page, 'canvasObjects')).length).toBe(1)
  let [r] = await table<Obj>(page, 'canvasObjects')
  expect(r.data.kind).toBe('rect')
  expect(r.data.radius).toBe(30)
  // select it and make it square-cornered
  await page.keyboard.press('v')
  await page.mouse.click(ax + 1, ay + 70)
  await expect(page.getByTestId('style-bar')).toBeVisible()
  await page.getByLabel('Corner roundness').fill('0')
  await expect.poll(async () => (await table<Obj>(page, 'canvasObjects'))[0].data.radius).toBe(0)
})

test('Rounded image crop: adjustable corners, kept when reopened', async ({ page }) => {
  await freshApp(page, '/workspace')
  await page.getByRole('button', { name: 'New board' }).first().click()
  await expect(page.getByTestId('editor')).toHaveAttribute('data-ready', 'true')
  const png = await page.evaluate(() => {
    const c = document.createElement('canvas')
    c.width = 200
    c.height = 100
    c.getContext('2d')!.fillRect(0, 0, 200, 100)
    return c.toDataURL('image/png').split(',')[1]
  })
  await page.getByRole('button', { name: 'Insert' }).click()
  const fc = page.waitForEvent('filechooser')
  await page.getByRole('button', { name: 'Image…' }).click()
  await (await fc).setFiles({ name: 'p.png', mimeType: 'image/png', buffer: Buffer.from(png, 'base64') })
  await expect(page.getByTestId('style-bar')).toBeVisible()
  await page.getByTestId('crop-image').click()
  await page.getByRole('radio', { name: 'Rounded' }).click()
  await page.getByLabel('Corner roundness').fill('50') // pill
  await page.getByTestId('save-crop').click()
  await waitSaved(page)
  const img = (await table<Obj>(page, 'canvasObjects')).find((o) => o.type === 'image')!
  expect(img.data.clipShape).toBe('rounded')
  expect(img.data.clipRound).toBe(0.5)
  // pill: the left end is a half circle, so the top-left corner point of the box is far outside the outline
  const xs = img.data.clip!.filter((_, i) => i % 2 === 0)
  expect(Math.min(...xs)).toBeGreaterThanOrEqual(0)
  await page.getByTestId('crop-image').click()
  await expect(page.getByLabel('Corner roundness')).toHaveValue('50')
})
