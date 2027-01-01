import { expect, test } from '@playwright/test'
import { freshApp, installPointer, table, waitSaved } from './helpers'

// Regression: lifting the Pencil and starting the next stroke within one frame used to
// delete the NEW stroke's live ink (it vanished while writing and came back on lift) and
// leave the previous stroke's live ink behind as a stray copy.
test('fast handwriting: the stroke being written stays visible; no stray copies', async ({ page }) => {
  await freshApp(page, '/workspace')
  await page.getByRole('button', { name: 'New board' }).first().click()
  await expect(page.getByTestId('editor')).toHaveAttribute('data-ready', 'true')
  await installPointer(page)
  for (let k = 0; k < 6; k++) {
    const r = await page.evaluate(async (k) => {
      const o = (window as unknown as { __toClient: (a: number, b: number, c: number) => number[] }).__toClient
      const ed = (window as unknown as { __orbit: { editor: () => { stage: () => { find: (s: string) => Array<{ _id: number; getLayer: () => unknown }> } } } }).__orbit.editor()
      const els = document.querySelectorAll('[data-testid=canvas] canvas')
      const el = els[els.length - 1]
      const f = (n: string, x: number, y: number, id: number) => {
        const [cx, cy] = o(0, x, y)
        el.dispatchEvent(new PointerEvent(n, { bubbles: true, pointerId: id, pointerType: 'pen', clientX: cx, clientY: cy, pressure: 0.5, buttons: n === 'pointerup' ? 0 : 1 }))
      }
      const live = () => ed.stage().find('.live-ink').filter((n) => n.getLayer())
      const y = 60 + k * 50
      f('pointerdown', -200, y, 1)
      for (let i = 1; i <= 20; i++) f('pointermove', -200 + i * 10, y, 1)
      f('pointerup', 0, y, 1)
      // next stroke starts in the same instant
      f('pointerdown', -200, y + 25, 2)
      for (let i = 1; i <= 5; i++) f('pointermove', -200 + i * 10, y + 25, 2)
      const writing = live().at(-1)!._id
      await new Promise((res) => requestAnimationFrame(() => requestAnimationFrame(() => requestAnimationFrame(res))))
      const after = live().map((n) => n._id)
      f('pointerup', -150, y + 25, 2)
      await new Promise((res) => setTimeout(res, 300))
      return { writingStillThere: after.includes(writing), liveAfter: after.length, leftover: live().length }
    }, k)
    expect(r.writingStillThere).toBe(true)
    expect(r.liveAfter).toBe(1) // only the stroke in progress
    expect(r.leftover).toBe(0) // nothing left behind once both are saved
  }
  await waitSaved(page)
  expect((await table(page, 'canvasObjects')).length).toBe(12)
})
