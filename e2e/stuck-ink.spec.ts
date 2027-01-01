import { expect, test, type Page } from '@playwright/test'
import { freshApp, installPointer, table, waitSaved } from './helpers'

async function newBoard(page: Page) {
  await freshApp(page, '/workspace')
  await page.getByRole('button', { name: 'New board' }).first().click()
  await expect(page.getByTestId('editor')).toHaveAttribute('data-ready', 'true')
  await installPointer(page)
  await page.keyboard.press('p')
}
const liveInk = (page: Page) =>
  page.evaluate(() => (window as unknown as { __orbit: { editor: () => { stage: () => { find: (s: string) => Array<{ getChildren: () => unknown[] }> } } } }).__orbit.editor().stage().find('.live-ink').reduce((n, g) => n + g.getChildren().length, 0))

/** pen down + moves on the canvas; the lift goes wherever `lift` says */
async function stroke(page: Page, lift: 'outside' | 'hover') {
  await page.evaluate((lift) => {
    const els = document.querySelectorAll('[data-testid=canvas] canvas')
    const el = els[els.length - 1]
    const r = el.getBoundingClientRect()
    const x0 = r.left + r.width / 2 - 100
    const y0 = r.top + r.height / 2
    const ev = (type: string, x: number, y: number, buttons: number) => new PointerEvent(type, { bubbles: true, pointerId: 77, pointerType: 'pen', clientX: x, clientY: y, pressure: buttons ? 0.5 : 0, buttons })
    el.dispatchEvent(ev('pointerdown', x0, y0, 1))
    for (let i = 1; i <= 20; i++) el.dispatchEvent(ev('pointermove', x0 + i * 10, y0 + Math.sin(i / 3) * 20, 1))
    if (lift === 'outside') {
      // iPadOS sometimes delivers the lift to another element (toolbar, a pet, the page behind)
      document.body.dispatchEvent(ev('pointerup', x0 + 200, y0, 0))
    } else {
      // Pencil hovering after lifting, with no pointerup seen at all
      el.dispatchEvent(ev('pointermove', x0 + 205, y0 - 30, 0))
    }
  }, lift)
}

for (const lift of ['outside', 'hover'] as const) {
  test(`handwriting finishes even when the lift is ${lift === 'outside' ? 'delivered outside the canvas' : 'missed (Pencil hovering)'}`, async ({ page }) => {
    await newBoard(page)
    await stroke(page, lift)
    // the stroke is saved and the temporary live ink is gone — nothing stuck on screen
    await expect.poll(async () => (await table<{ type: string }>(page, 'canvasObjects')).filter((o) => o.type === 'stroke').length).toBe(1)
    await expect.poll(() => liveInk(page)).toBe(0)
    await waitSaved(page)
  })
}
