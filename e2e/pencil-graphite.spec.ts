import { expect, test } from '@playwright/test'
import { freshApp, installPointer, waitSaved } from './helpers'

type W = { __toClient: (s: number, x: number, y: number) => number[]; __ptr: (t: string, id: number, pts: number[][]) => void }

/** alpha of the ink canvas pixels in a client-space box: [mean alpha over inked pixels, share of see-through pixels] */
async function inkStats(page: import('@playwright/test').Page, x0: number, y0: number, x1: number, y1: number) {
  return page.evaluate(
    ([x0, y0, x1, y1]) => {
      // the content layer canvas (the one strokes live in)
      const cvs = [...document.querySelectorAll<HTMLCanvasElement>('[data-testid=canvas] canvas')]
      let best = { sum: 0, n: 0, holes: 0 }
      for (const c of cvs) {
        const r = c.getBoundingClientRect()
        const k = c.width / r.width
        const g = c.getContext('2d')!
        const d = g.getImageData((x0 - r.left) * k, (y0 - r.top) * k, (x1 - x0) * k, (y1 - y0) * k).data
        let sum = 0, n = 0, holes = 0
        for (let i = 3; i < d.length; i += 4) {
          if (d[i] > 8) {
            sum += d[i]
            n++
          } else holes++
        }
        if (n > best.n) best = { sum, n, holes }
      }
      return { mean: best.n ? best.sum / best.n : 0, inked: best.n }
    },
    [x0, y0, x1, y1],
  )
}

test('pencil is graphite: grainy texture, light pressure faint, firm pressure dark', async ({ page }) => {
  await freshApp(page, '/workspace')
  await page.getByRole('button', { name: 'New board' }).first().click()
  await expect(page.getByTestId('editor')).toHaveAttribute('data-ready', 'true')
  await installPointer(page)
  await page.keyboard.press('b') // pencil
  // a wave from light (0.1) to firm (0.95) pressure
  const world: number[][] = []
  for (let i = 0; i <= 80; i++) world.push([-200 + i * 5, 40 * Math.sin(i / 12), 0.1 + (0.85 * i) / 80])
  const pts = await page.evaluate((w) => w.map(([x, y, p]) => [...(window as unknown as W).__toClient(0, x, y).slice(0, 2), p]), world)
  await page.evaluate((p) => (window as unknown as W).__ptr('pen', 7, p), pts)
  await waitSaved(page)
  await page.waitForTimeout(300)
  const [ax, ay] = pts[8]
  const [bx, by] = pts[72]
  const light = await inkStats(page, ax - 10, ay - 10, ax + 10, ay + 10)
  const dark = await inkStats(page, bx - 10, by - 10, bx + 10, by + 10)
  expect(light.inked).toBeGreaterThan(5)
  expect(dark.inked).toBeGreaterThan(5)
  // firm pressure is clearly darker
  expect(dark.mean).toBeGreaterThan(light.mean * 1.4)
  // and it's grainy: not a solid fill (solid ink would sit at ~255 everywhere inside)
  expect(dark.mean).toBeLessThan(235)
  const box = (await page.getByTestId('canvas').boundingBox())!
  const xs = pts.map((p) => p[0])
  const ys = pts.map((p) => p[1])
  await page.screenshot({
    path: 'test-results/pencil-graphite.png',
    clip: { x: Math.max(box.x, Math.min(...xs) - 20), y: Math.min(...ys) - 30, width: Math.max(...xs) - Math.min(...xs) + 40, height: Math.max(...ys) - Math.min(...ys) + 60 },
  })
})
