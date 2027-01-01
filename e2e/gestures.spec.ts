import { expect, test, type Page } from '@playwright/test'
import { drawLocal, freshApp, installPointer, table, waitSaved } from './helpers'

/** n fingers down together, optionally spread apart (pinch), then all lift. */
async function fingers(page: Page, n: number, spread = 0) {
  await page.evaluate(
    ([n, spread]) => {
      const els = document.querySelectorAll('[data-testid=canvas] canvas')
      const el = els[els.length - 1]
      const r = el.getBoundingClientRect()
      const pts = Array.from({ length: n }, (_, i) => ({ id: 40 + i, x: r.left + r.width / 2 + (i - (n - 1) / 2) * 60, y: r.top + r.height / 2 }))
      const f = (name: string, p: { id: number; x: number; y: number }) =>
        el.dispatchEvent(new PointerEvent(name, { bubbles: true, cancelable: true, pointerId: p.id, pointerType: 'touch', clientX: p.x, clientY: p.y, buttons: name === 'pointerup' ? 0 : 1 }))
      pts.forEach((p) => f('pointerdown', p))
      if (spread) for (let k = 1; k <= 5; k++) pts.forEach((p, i) => f('pointermove', { ...p, x: p.x + (i - (n - 1) / 2) * spread * (k / 5) }))
      pts.forEach((p, i) => f('pointerup', { ...p, x: p.x + (spread ? (i - (n - 1) / 2) * spread : 0) }))
    },
    [n, spread] as const,
  )
}

test('two-finger tap undoes, three-finger tap redoes, pinching does neither', async ({ page }) => {
  await freshApp(page, '/workspace')
  await page.getByRole('button', { name: 'New board' }).first().click()
  await expect(page.getByTestId('editor')).toHaveAttribute('data-ready', 'true')
  await installPointer(page)
  await drawLocal(page, 0, [-200, 100], [0, 120])
  await drawLocal(page, 0, [-200, 200], [0, 220])
  await waitSaved(page)
  const count = async () => (await table(page, 'canvasObjects')).length
  expect(await count()).toBe(2)

  await fingers(page, 2)
  await expect(page.getByText('Undo', { exact: true })).toBeVisible()
  await waitSaved(page)
  expect(await count()).toBe(1)

  await fingers(page, 3)
  await waitSaved(page)
  expect(await count()).toBe(2)

  // a real pinch (fingers move) only zooms
  const before = await page.evaluate(() => (window as unknown as { __orbit: { editor: () => { getViewport: () => { scale: number } } } }).__orbit.editor().getViewport().scale)
  await fingers(page, 2, 120)
  const after = await page.evaluate(() => (window as unknown as { __orbit: { editor: () => { getViewport: () => { scale: number } } } }).__orbit.editor().getViewport().scale)
  expect(after).toBeGreaterThan(before)
  await page.waitForTimeout(700)
  expect(await count()).toBe(2)
})

test('repeated undo taps show one notification, not a stack', async ({ page }) => {
  await freshApp(page, '/workspace')
  await page.getByRole('button', { name: 'New board' }).first().click()
  await expect(page.getByTestId('editor')).toHaveAttribute('data-ready', 'true')
  await installPointer(page)
  for (let i = 0; i < 4; i++) await drawLocal(page, 0, [-200, 60 * i], [0, 60 * i + 10])
  await waitSaved(page)
  for (let i = 0; i < 4; i++) {
    await fingers(page, 2)
    await page.waitForTimeout(80)
  }
  await expect(page.getByText('Undo', { exact: true })).toHaveCount(1)
  await waitSaved(page)
  expect(await table(page, 'canvasObjects')).toHaveLength(0)
  await fingers(page, 3)
  await expect(page.getByText('Redo', { exact: true })).toHaveCount(1) // replaces the Undo notice
  await expect(page.getByText('Undo', { exact: true })).toHaveCount(0)
})
