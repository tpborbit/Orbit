import { expect, test, type Page } from '@playwright/test'
import { freshApp, installPointer, table, waitSaved } from './helpers'

type Obj = { type: string; x: number; y: number; data: { points: number[] } }

/** shaky horizontal pen line, 4 ms apart like a 240 Hz Pencil */
async function shaky(page: Page, y0: number) {
  await page.evaluate((y0) => {
    const o = (window as unknown as { __toClient: (a: number, b: number, c: number) => number[] }).__toClient
    const els = document.querySelectorAll('[data-testid=canvas] canvas')
    const el = els[els.length - 1]
    const pts = Array.from({ length: 120 }, (_, i) => o(0, -250 + i * 4, y0 + (i % 2 ? 3 : -3)))
    const t0 = performance.now()
    const f = (n: string, [x, y]: number[], k: number) =>
      el.dispatchEvent(new PointerEvent(n, { bubbles: true, cancelable: true, pointerId: 31, pointerType: 'pen', clientX: x, clientY: y, pressure: 0.5, buttons: n === 'pointerup' ? 0 : 1 }))
    void t0
    pts.forEach((p, k) => f(k ? 'pointermove' : 'pointerdown', p, k))
    f('pointerup', pts[pts.length - 1], pts.length)
  }, y0)
}
// how far the middle of a stroke wanders from its centre line
const wobble = (o: Obj) => {
  const p = o.data.points
  const ys: number[] = []
  for (let i = 0; i < p.length; i += 3) ys.push(o.y + p[i + 1])
  const mid = ys.slice(Math.floor(ys.length * 0.25), Math.floor(ys.length * 0.75))
  const avg = mid.reduce((a, b) => a + b, 0) / mid.length
  return Math.max(...mid.map((y) => Math.abs(y - avg)))
}

test('stabilisation: per-tool slider, smoother lines when stronger, end point reached', async ({ page }) => {
  await freshApp(page, '/workspace')
  await page.getByRole('button', { name: 'New board' }).click()
  await expect(page.getByTestId('editor')).toHaveAttribute('data-ready', 'true')
  await installPointer(page)
  const pen = page.getByTestId('pen-button')
  await pen.click() // pen already active → opens type + stabilisation
  const slider = page.getByLabel('Fountain pen stabilisation')
  await slider.fill('0')
  await expect(page.getByTestId('stabilize-value')).toHaveText('Off')
  await page.keyboard.press('Escape')
  await shaky(page, 100)
  await waitSaved(page)

  await pen.click()
  await slider.fill('80')
  await page.keyboard.press('Escape')
  await shaky(page, 300)
  await waitSaved(page)

  const strokes = (await table<Obj>(page, 'canvasObjects')).filter((o) => o.type === 'stroke').sort((a, b) => a.y - b.y)
  const [raw, smooth] = strokes.map(wobble)
  expect(raw).toBeGreaterThan(2)
  expect(smooth).toBeLessThan(raw / 3)
  // the stabilised stroke still ends where the pen lifted
  const s = strokes[1]
  const n = s.data.points.length
  expect(s.x + s.data.points[n - 3]).toBeCloseTo(-250 + 119 * 4, 0)

  // remembered after reload; pencil has its own setting
  await page.reload()
  await expect(page.getByTestId('editor')).toHaveAttribute('data-ready', 'true')
  await page.getByTestId('pen-button').click()
  await expect(page.getByLabel('Fountain pen stabilisation')).toHaveValue('80')
  await page.keyboard.press('Escape')
  await page.keyboard.press('b')
  await page.getByRole('button', { name: /^Pencil/ }).click()
  await expect(page.getByLabel('Pencil stabilisation')).toHaveValue('25')
})
