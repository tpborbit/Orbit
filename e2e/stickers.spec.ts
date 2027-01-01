import gifenc from 'gifenc'
const { GIFEncoder, quantize, applyPalette } = gifenc
import { expect, test, type Page } from '@playwright/test'
import { freshApp, installPointer, table, waitSaved } from './helpers'

type Obj = { id: string; type: string; width: number; data: { fileId: string } }
type Sticker = { id: string; fileId: string; animated: boolean; source: string }

/** 2-frame animated GIF: red, then blue (40×40, 200 ms per frame). */
function twoFrameGif() {
  const enc = GIFEncoder()
  for (const [r, g, b] of [[255, 0, 0], [0, 0, 255]]) {
    const data = new Uint8Array(40 * 40 * 4)
    for (let i = 0; i < data.length; i += 4) Object.assign(data, { [i]: r, [i + 1]: g, [i + 2]: b, [i + 3]: 255 })
    const palette = quantize(data, 16)
    enc.writeFrame(applyPalette(data, palette), 40, 40, { palette, delay: 200 })
  }
  enc.finish()
  return Buffer.from(enc.bytes())
}

async function newBoard(page: Page) {
  await freshApp(page, '/workspace')
  await page.getByRole('button', { name: 'New board' }).first().click()
  await expect(page.getByTestId('editor')).toHaveAttribute('data-ready', 'true')
  await installPointer(page)
}

/** centre pixel of the first image node's current picture on the canvas */
const imagePixel = (page: Page) =>
  page.evaluate(() => {
    const st = (window as unknown as { __orbit: { editor: () => { stage: () => { find: (s: string) => Array<{ image: () => CanvasImageSource & { width: number; height: number } }> } } } }).__orbit.editor().stage()
    const n = st.find('Image')[0]
    if (!n) return null
    const src = n.image()
    const c = document.createElement('canvas')
    c.width = src.width
    c.height = src.height
    const ctx = c.getContext('2d')!
    ctx.drawImage(src, 0, 0)
    const d = ctx.getImageData(Math.floor(c.width / 2), Math.floor(c.height / 2), 1, 1).data
    return [d[0], d[1], d[2]]
  })

test('built-in stickers: insert from the toolbar or + menu; the file is reused', async ({ page }) => {
  await newBoard(page)
  await page.getByTestId('sticker-button').click()
  await expect(page.getByTestId('sticker-panel')).toBeVisible()
  await page.getByRole('button', { name: 'Add sticker EXAM' }).click()
  await waitSaved(page)
  // again from the + menu, and an emoji
  await page.getByRole('button', { name: 'Insert' }).click()
  await page.getByRole('button', { name: 'Stickers & GIFs…' }).click()
  await page.getByRole('button', { name: 'Add sticker EXAM' }).click()
  await page.getByTestId('sticker-button').click()
  await page.getByRole('button', { name: 'Emoji' }).click()
  await page.getByRole('button', { name: 'Add sticker 📌' }).click()
  await expect.poll(async () => (await table<Obj>(page, 'canvasObjects')).length).toBe(3)
  await waitSaved(page)
  const objs = (await table<Obj>(page, 'canvasObjects')).filter((o) => o.type === 'image')
  expect(objs.filter((o) => o.data.fileId === 'sticker-label-exam')).toHaveLength(2)
  expect((await table(page, 'files')).length).toBe(2) // label stored once + emoji
})

test('My stickers: import an animated GIF, it plays on the page; save an image as a sticker', async ({ page }) => {
  await newBoard(page)
  await page.getByTestId('sticker-button').click()
  await page.getByRole('radio', { name: 'My stickers' }).click()
  const fc = page.waitForEvent('filechooser')
  await page.getByTestId('add-my-sticker').click()
  await (await fc).setFiles({ name: 'blink.gif', mimeType: 'image/gif', buffer: twoFrameGif() })
  await expect(page.getByTestId('my-sticker')).toHaveCount(1)
  const [st] = await table<Sticker>(page, 'stickers')
  expect(st.animated).toBe(true)
  await page.getByTestId('my-sticker').click()
  await waitSaved(page)
  // the picture on the canvas changes between red and blue
  const seen = new Set<string>()
  for (let i = 0; i < 12 && seen.size < 2; i++) {
    const px = await imagePixel(page)
    if (px) seen.add(px[0] > 200 ? 'red' : px[2] > 200 ? 'blue' : 'other')
    await page.waitForTimeout(90)
  }
  expect([...seen].sort()).toEqual(['blue', 'red'])

  // hold an image → Save to My stickers
  const o = (await table<Obj>(page, 'canvasObjects'))[0]
  void o
  await page.keyboard.press('Escape')
  const box = await page.evaluate(() => {
    const st = (window as unknown as { __orbit: { editor: () => { stage: () => { find: (s: string) => Array<{ getClientRect: () => { x: number; y: number; width: number; height: number } }> } } } }).__orbit.editor().stage()
    return st.find('Image')[0].getClientRect()
  })
  const r = (await page.getByTestId('canvas').boundingBox())!
  const [x, y] = [r.x + box.x + box.width / 2, r.y + box.y + box.height / 2]
  await page.evaluate(([x, y]) => {
    const els = document.querySelectorAll('[data-testid=canvas] canvas')
    els[els.length - 1].dispatchEvent(new PointerEvent('pointerdown', { bubbles: true, pointerId: 9, pointerType: 'touch', clientX: x, clientY: y, buttons: 1 }))
  }, [x, y] as const)
  await page.waitForTimeout(700)
  await page.evaluate(([x, y]) => {
    const els = document.querySelectorAll('[data-testid=canvas] canvas')
    els[els.length - 1].dispatchEvent(new PointerEvent('pointerup', { bubbles: true, pointerId: 9, pointerType: 'touch', clientX: x, clientY: y }))
  }, [x, y] as const)
  await page.getByTestId('context-menu').getByRole('menuitem', { name: 'Save to My stickers' }).click()
  await expect.poll(async () => (await table(page, 'stickers')).length).toBe(2)
})

test('GIF search (GIPHY): asks for a key, searches, adds the GIF to the page and to My stickers', async ({ page }) => {
  const gif = twoFrameGif()
  let asked = ''
  await page.route(/api\.giphy\.com\/v1\//, (r) => {
    asked = r.request().url()
    return r.fulfill({
      json: {
        data: [
          {
            id: 'abc',
            title: 'Study cat',
            images: {
              fixed_width: { url: 'https://media.giphy.com/media/abc/200w.gif', width: '200', height: '200' },
              downsized: { url: 'https://media.giphy.com/media/abc/giphy-downsized.gif', width: '40', height: '40' },
              original: { url: 'https://media.giphy.com/media/abc/giphy.gif', width: '40', height: '40' },
            },
          },
        ],
      },
    })
  })
  await page.route(/media\.giphy\.com/, (r) => r.fulfill({ body: gif, contentType: 'image/gif', headers: { 'access-control-allow-origin': '*' } }))
  await newBoard(page)
  await page.getByTestId('sticker-button').click()
  await page.getByRole('radio', { name: 'GIFs' }).click()
  await expect(page.getByTestId('giphy-setup')).toBeVisible()
  await page.getByLabel('GIPHY API key').fill('test-key-123')
  await page.getByTestId('save-giphy-key').click()
  await page.getByLabel('Search GIFs').fill('study')
  await expect(page.getByTestId('giphy-result')).toHaveCount(1)
  expect(asked).toContain('api_key=test-key-123')
  expect(asked).toContain('q=study')
  await expect(page.getByText(/Powered by GIPHY/)).toBeVisible()
  await page.getByTestId('giphy-result').click()
  await expect.poll(async () => (await table(page, 'stickers')).length).toBe(1)
  await expect.poll(async () => (await table(page, 'canvasObjects')).length).toBe(1)
  const [st] = await table<Sticker>(page, 'stickers')
  expect(st.source).toBe('giphy')
  expect((await table<Obj>(page, 'canvasObjects'))[0].data.fileId).toBe(st.fileId)
})
