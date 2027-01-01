import { expect, test } from '@playwright/test'
import { freshApp, table, waitSaved, settled } from './helpers'

type Img = { type: string; data: { naturalWidth: number; crop?: { x: number; width: number } } }

test('large photos are drawn from a smaller copy (no freeze on iPad); crop still maps correctly', async ({ page }) => {
  await freshApp(page, '/workspace')
  await page.getByRole('button', { name: 'New board' }).first().click()
  await expect(page.getByTestId('editor')).toHaveAttribute('data-ready', 'true')
  const png = await page.evaluate(async () => {
    const c = document.createElement('canvas')
    c.width = 6000
    c.height = 3000
    const g = c.getContext('2d')!
    g.fillStyle = '#ff0000'
    g.fillRect(0, 0, 3000, 3000)
    g.fillStyle = '#0000ff'
    g.fillRect(3000, 0, 3000, 3000)
    const b = await new Promise<Blob>((r) => c.toBlob((x) => r(x!), 'image/png'))
    const a = new Uint8Array(await b.arrayBuffer())
    let s = ''
    for (let i = 0; i < a.length; i += 0x8000) s += String.fromCharCode(...a.subarray(i, i + 0x8000))
    return btoa(s)
  })
  await page.getByRole('button', { name: 'Insert' }).click()
  const fc = page.waitForEvent('filechooser')
  await page.getByRole('button', { name: 'Image…' }).click()
  await (await fc).setFiles({ name: 'camera.png', mimeType: 'image/png', buffer: Buffer.from(png, 'base64') })
  await expect.poll(async () => (await table<Img>(page, 'canvasObjects')).some((o) => o.type === 'image'), { timeout: 15_000 }).toBe(true)
  await waitSaved(page)
  const img = (await table<Img>(page, 'canvasObjects')).find((o) => o.type === 'image')!
  expect(img.data.naturalWidth).toBe(6000) // the original is kept

  const sourceWidth = () =>
    page.evaluate(() => {
      const st = (window as unknown as { __orbit: { editor: () => { stage: () => { find: (s: string) => Array<{ image: () => { width: number } }> } } } }).__orbit.editor().stage()
      return st.find('Image')[0]?.image()?.width ?? 0
    })
  await expect.poll(sourceWidth).toBeLessThanOrEqual(2560)
  expect(await sourceWidth()).toBeGreaterThan(1000)

  // tap the photo: it selects (style bar with Crop)
  await page.keyboard.press('Escape')
  const r = await page.evaluate(() => {
    const st = (window as unknown as { __orbit: { editor: () => { stage: () => { find: (s: string) => Array<{ getClientRect: () => { x: number; y: number; width: number; height: number } }> } } } }).__orbit.editor().stage()
    return st.find('Image')[0].getClientRect()
  })
  const cv = (await page.getByTestId('canvas').boundingBox())!
  await page.keyboard.press('v')
  await page.mouse.click(cv.x + r.x + r.width / 2, cv.y + r.y + r.height / 2)
  await page.getByTestId('crop-image').click()
  await settled(page)

  // crop to the right (blue) half
  const h = (await page.getByTestId('crop-tl').boundingBox())!
  const area = (await page.getByTestId('crop-area').boundingBox())!
  await page.mouse.move(h.x + h.width / 2, h.y + h.height / 2)
  await page.mouse.down()
  await page.mouse.move(area.x + area.width / 2 + 2, h.y + h.height / 2, { steps: 6 })
  await page.mouse.up()
  await page.getByTestId('save-crop').click()
  await waitSaved(page)
  const crop = (await table<Img>(page, 'canvasObjects')).find((o) => o.type === 'image')!.data.crop!
  expect(crop.x).toBeGreaterThan(2900)

  // what's drawn is the blue half, at its left edge too
  const colourAt = (fx: number) =>
    page.evaluate((fx) => {
      const st = (window as unknown as { __orbit: { editor: () => { stage: () => { find: (s: string) => Array<{ toCanvas: () => HTMLCanvasElement }> } } } }).__orbit.editor().stage()
      const c = st.find('Image')[0].toCanvas()
      const d = c.getContext('2d')!.getImageData(Math.floor(c.width * fx), Math.floor(c.height / 2), 1, 1).data
      return [d[0], d[2]]
    }, fx)
  for (const fx of [0.05, 0.5, 0.95]) {
    const [r, b] = await colourAt(fx)
    expect(b).toBeGreaterThan(200)
    expect(r).toBeLessThan(60)
  }
})
