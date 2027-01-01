import { expect, test } from '@playwright/test'
import { freshApp, installPointer, table, waitSaved } from './helpers'

type W = { __toClient: (s: number, x: number, y: number) => number[]; __ptr: (t: string, id: number, pts: number[][]) => void }

test('iPad Pencil lift-off: no stray dot and no pinched end when pressure falls to 0', async ({ page }) => {
  await freshApp(page, '/workspace')
  await page.getByRole('button', { name: 'New board' }).first().click()
  await expect(page.getByTestId('editor')).toHaveAttribute('data-ready', 'true')
  await installPointer(page)
  await page.keyboard.press('p')
  // a fast stroke; the last samples: pressure drops 0.3 → 0.08 → 0.02, then a 0-pressure sample 30 px away
  const world: number[][] = []
  for (let i = 0; i <= 20; i++) world.push([-100 + i * 10, 0, 0.6])
  world.push([110, 2, 0.3], [115, 3, 0.08], [118, 4, 0.02], [125, 34, 0])
  const pts = await page.evaluate((w) => w.map(([x, y, p]) => [...(window as unknown as W).__toClient(0, x, y).slice(0, 2), p]), world)
  await page.evaluate((p) => (window as unknown as W).__ptr('pen', 7, p), pts)
  await waitSaved(page)
  const [s] = await table<{ y: number; height: number; data: { points: number[] } }>(page, 'canvasObjects')
  const p = s.data.points
  const ys = p.filter((_, i) => i % 3 === 1)
  const ps = p.filter((_, i) => i % 3 === 2)
  // the 0-pressure sample (30 px below) is not part of the line
  expect(Math.max(...ys) - Math.min(...ys)).toBeLessThan(12)
  // the end keeps a steady width (no 0.02 pinch, no 0.5 blob)
  expect(Math.min(...ps.slice(-5))).toBeGreaterThan(0.38)
  expect(Math.max(...ps)).toBeLessThanOrEqual(0.61)
})
