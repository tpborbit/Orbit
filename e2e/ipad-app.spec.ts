import { expect, test, type Page } from '@playwright/test'
import { freshApp, table } from './helpers'

type W = { __orbit: { store: { getState: () => { tool: string; setTool: (t: string) => void } } } }
const tool = (page: Page) => page.evaluate(() => (window as unknown as W).__orbit.store.getState().tool)
const setTool = (page: Page, t: string) => page.evaluate((t) => (window as unknown as W).__orbit.store.getState().setTool(t), t)
const tap = (page: Page, action: string) => page.evaluate((a) => window.dispatchEvent(new CustomEvent('orbit:pencil-tap', { detail: a })), action)

async function notebook(page: Page) {
  await freshApp(page, '/documents')
  await page.getByRole('button', { name: 'New notebook' }).first().click()
  await page.getByRole('button', { name: 'Create' }).click()
  await expect(page.getByTestId('editor')).toHaveAttribute('data-ready', 'true')
}

test('Apple Pencil double-tap follows the iPad setting', async ({ page }) => {
  await notebook(page)
  await setTool(page, 'highlighter')
  // "Switch between current tool and eraser"
  await tap(page, 'switchEraser')
  await expect.poll(() => tool(page)).toBe('eraser')
  await tap(page, 'switchEraser')
  await expect.poll(() => tool(page)).toBe('highlighter')
  // "Switch between current tool and last used"
  await setTool(page, 'pencil')
  await tap(page, 'switchPrevious')
  await expect.poll(() => tool(page)).toBe('highlighter')
  await tap(page, 'switchPrevious')
  await expect.poll(() => tool(page)).toBe('pencil')
  // "Off"
  await tap(page, 'ignore')
  await expect.poll(() => tool(page)).toBe('pencil')
})

test('image tool (iPad app): recent photos panel, tap a photo to add it', async ({ page }) => {
  await page.addInitScript(() => {
    const c = document.createElement('canvas')
    c.width = 400
    c.height = 300
    const g = c.getContext('2d')!
    g.fillStyle = '#e94'
    g.fillRect(0, 0, 400, 300)
    const url = c.toDataURL('image/png')
    const bytes = Uint8Array.from(atob(url.split(',')[1]), (ch) => ch.charCodeAt(0))
    const file = new File([bytes], 'Photo.png', { type: 'image/png' })
    ;(window as unknown as { __orbitPhotoMock: unknown }).__orbitPhotoMock = {
      status: 'granted',
      photos: [1, 2, 3, 4].map((i) => ({ id: 'p' + i, thumb: url, width: 400, height: 300, file })),
    }
  })
  await notebook(page)
  await page.getByTestId('image-button').click()
  await expect(page.getByTestId('photo-panel')).toBeVisible()
  await expect(page.getByTestId('photo-thumb')).toHaveCount(4)
  // tidy square tiles in one row, none overlapping (Safari squashed aspect-ratio tiles before)
  const boxes = await page.getByTestId('photo-thumb').evaluateAll((els) => els.map((e) => e.getBoundingClientRect().toJSON() as DOMRect))
  for (const b of boxes) expect(Math.abs(b.width - b.height)).toBeLessThan(1.5)
  expect(boxes[0].width).toBeGreaterThan(70)
  for (let i = 1; i < boxes.length; i++) expect(boxes[i].left).toBeGreaterThanOrEqual(boxes[i - 1].right)
  await expect(page.getByTestId('photo-camera')).toBeVisible()
  await expect(page.getByTestId('photo-files')).toBeVisible()
  await page.getByTestId('photo-thumb').nth(1).click()
  await expect(page.getByTestId('photo-panel')).toHaveCount(0)
  await expect.poll(async () => (await table<{ type: string }>(page, 'canvasObjects')).filter((o) => o.type === 'image').length).toBe(1)
})

test('image tool on the website still opens the file picker', async ({ page }) => {
  await notebook(page)
  const chooser = page.waitForEvent('filechooser')
  await page.getByTestId('image-button').click()
  await chooser
  await expect(page.getByTestId('photo-panel')).toHaveCount(0)
})
