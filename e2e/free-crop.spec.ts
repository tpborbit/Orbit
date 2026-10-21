import { expect, test, type Page } from '@playwright/test'
import { freshApp, installPointer, table, waitSaved } from './helpers'

type Img = { type: string; x: number; y: number; width: number; height: number; data: { crop?: { x: number; y: number; width: number; height: number }; clip?: number[] } }

async function boardWithImage(page: Page) {
  await freshApp(page, '/workspace')
  await page.getByRole('button', { name: 'New board' }).click()
  await expect(page.getByTestId('editor')).toHaveAttribute('data-ready', 'true')
  await installPointer(page)
  const png = await page.evaluate(() => {
    const c = document.createElement('canvas')
    c.width = 200
    c.height = 100
    const g = c.getContext('2d')!
    g.fillStyle = '#f00'
    g.fillRect(0, 0, 100, 100)
    g.fillStyle = '#00f'
    g.fillRect(100, 0, 100, 100)
    return c.toDataURL('image/png').split(',')[1]
  })
  await page.getByRole('button', { name: 'Insert' }).click()
  const fc = page.waitForEvent('filechooser')
  await page.getByRole('button', { name: 'Image…' }).click()
  await (await fc).setFiles({ name: 'two.png', mimeType: 'image/png', buffer: Buffer.from(png, 'base64') })
  await expect(page.getByTestId('style-bar')).toBeVisible()
  await waitSaved(page)
}

test('freehand crop: trace with a dashed line, keep only the traced shape, undo with Reset', async ({ page }) => {
  await boardWithImage(page)
  await page.getByTestId('crop-image').click()
  await page.getByRole('radio', { name: 'Freehand' }).click()
  const a = (await page.getByTestId('crop-area').boundingBox())!
  // a triangle in the left (red) half: natural (10,10) → (90,10) → (50,90)
  const k = a.width / 200
  const P = (x: number, y: number) => [a.x + x * k, a.y + y * k] as const
  const tri: Array<readonly [number, number]> = []
  for (let t = 0; t <= 1; t += 0.1) tri.push(P(10 + 80 * t, 10))
  for (let t = 0; t <= 1; t += 0.1) tri.push(P(90 - 40 * t, 10 + 80 * t))
  for (let t = 0; t <= 1; t += 0.1) tri.push(P(50 - 40 * t, 90 - 80 * t))
  await page.mouse.move(...tri[0])
  await page.mouse.down()
  for (const p of tri.slice(1, 15)) await page.mouse.move(...p)
  // while tracing: an open dashed line follows the finger
  const dash = page.getByTestId('crop-dash')
  await expect(dash).toHaveAttribute('stroke-dasharray', '6 5')
  expect(await dash.evaluate((e) => e.tagName)).toBe('polyline')
  for (const p of tri.slice(15)) await page.mouse.move(...p)
  await page.mouse.up()
  // let go: the dashed outline closes and the outside dims
  expect(await dash.evaluate((e) => e.tagName)).toBe('polygon')
  await page.getByTestId('save-crop').click()
  await waitSaved(page)
  const img = (await table<Img>(page, 'canvasObjects')).find((o) => o.type === 'image')!
  expect(img.data.clip!.length).toBeGreaterThan(20)
  const c = img.data.crop!
  expect(c.x).toBeGreaterThanOrEqual(8)
  expect(c.x + c.width).toBeLessThanOrEqual(92)
  expect(c.y + c.height).toBeLessThanOrEqual(92)

  // on the page: the triangle is there, the corners of its box are cut away
  const hit = (fx: number, fy: number) =>
    page.evaluate(
      ([fx, fy]) => {
        const st = (window as unknown as { __orbit: { editor: () => { stage: () => { find: (s: string) => Array<{ getClientRect: () => { x: number; y: number; width: number; height: number } }>; getIntersection: (p: { x: number; y: number }) => unknown } } } }).__orbit.editor().stage()
        const r = st.find('Image')[0].getClientRect()
        return !!st.getIntersection({ x: r.x + r.width * fx, y: r.y + r.height * fy })
      },
      [fx, fy] as const,
    )
  expect(await hit(0.5, 0.4)).toBe(true) // inside the triangle
  expect(await hit(0.05, 0.92)).toBe(false) // bottom-left corner: outside the shape

  // reopen: still in Freehand with the shape; Reset brings the whole image back
  await page.getByTestId('crop-image').click()
  await expect(page.getByRole('radio', { name: 'Freehand' })).toHaveAttribute('aria-checked', 'true')
  await expect(page.getByTestId('crop-dash')).toBeVisible()
  await page.getByRole('button', { name: 'Reset' }).click()
  await page.getByTestId('save-crop').click()
  await waitSaved(page)
  const back = (await table<Img>(page, 'canvasObjects')).find((o) => o.type === 'image')!
  expect(back.data.clip).toBeUndefined()
  expect(back.data.crop).toBeUndefined()
})
