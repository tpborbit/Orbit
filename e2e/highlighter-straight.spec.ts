import { expect, test } from '@playwright/test'
import { freshApp, installPointer, table, waitSaved } from './helpers'
type W = { __toClient: (s: number, x: number, y: number) => number[]; __ptr: (t: string, id: number, pts: number[][]) => void }

test('highlighter: a wobbly swipe lands as a straight line (toggle in its options); pen icons show their colour', async ({ page }) => {
  await freshApp(page, '/workspace')
  await page.getByRole('button', { name: 'New board' }).first().click()
  await expect(page.getByTestId('editor')).toHaveAttribute('data-ready', 'true')
  await installPointer(page)
  await page.keyboard.press('i')
  await expect(page.getByTestId('highlighter-straight')).toHaveAttribute('aria-pressed', 'true')
  const swipe = (dy: number) => {
    const w: number[][] = []
    for (let i = 0; i <= 40; i++) w.push([-150 + i * 7, dy + Math.sin(i / 2) * 2.5, 0.5])
    return w
  }
  const draw = async (w: number[][]) => {
    const c = await page.evaluate((w) => w.map(([x, y, p]) => [...(window as unknown as W).__toClient(0, x, y).slice(0, 2), p]), w)
    await page.evaluate((p) => (window as unknown as W).__ptr('pen', 3, p), c)
    await waitSaved(page)
  }
  type S = { y: number; height: number; data: { points: number[]; tool: string } }
  await draw(swipe(0))
  let [s] = await table<S>(page, 'canvasObjects')
  let ys = s.data.points.filter((_, i) => i % 3 === 1)
  expect(Math.max(...ys) - Math.min(...ys)).toBeLessThan(0.01) // straight and level
  // switch it off: freehand again
  await page.getByTestId('highlighter-straight').click()
  await expect(page.getByTestId('highlighter-straight')).toHaveAttribute('aria-pressed', 'false')
  await draw(swipe(80))
  s = (await table<S>(page, 'canvasObjects')).sort((a, b) => a.y - b.y)[1]
  ys = s.data.points.filter((_, i) => i % 3 === 1)
  expect(Math.max(...ys) - Math.min(...ys)).toBeGreaterThan(2)

  // tool icons take the colour you picked
  await page.keyboard.press('b') // pencil
  await page.getByTestId('palette').getByRole('button', { name: 'Colour #ff3b30', exact: true }).click()
  await expect(page.getByTestId('tool-tint-pencil')).toHaveAttribute('data-ink-color', '#ff3b30')
})
