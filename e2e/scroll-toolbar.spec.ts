import { expect, test } from '@playwright/test'
import { freshApp } from './helpers'

const vp = (page: import('@playwright/test').Page) =>
  page.evaluate(
    () =>
      (window as unknown as { __orbit?: { editor: () => { getViewport: () => { x: number; y: number; scale: number } } | null } }).__orbit?.editor()?.getViewport() ?? { x: 0, y: 0, scale: 0 },
  )

test('PDF scrolls like a notebook: centred, momentum, clamped, scrollbar jumps', async ({ page }) => {
  await page.setViewportSize({ width: 820, height: 1180 }) // iPad portrait
  await freshApp(page, '/documents')
  await page.getByTestId('import-pdf').click()
  const fc = page.waitForEvent('filechooser')
  await page.getByTestId('choose-pdf').click()
  await (await fc).setFiles('e2e/fixtures/planner.pdf')
  await page.getByTestId('import-confirm').click()
  await expect(page.getByTestId('editor')).toHaveAttribute('data-ready', 'true')
  await expect.poll(async () => (await vp(page)).scale).toBeLessThan(1.5)
  await expect.poll(async () => (await vp(page)).scale).toBeGreaterThan(0.5)
  const start = await vp(page)

  // finger flick upward with sideways drift
  await page.evaluate(async () => {
    const els = document.querySelectorAll('[data-testid=canvas] canvas')
    const el = els[els.length - 1]
    const f = (n: string, x: number, y: number) =>
      el.dispatchEvent(new PointerEvent(n, { bubbles: true, cancelable: true, pointerId: 3, pointerType: 'touch', clientX: x, clientY: y, buttons: n === 'pointerup' ? 0 : 1, width: 30, height: 30 }))
    f('pointerdown', 400, 900)
    for (let i = 1; i <= 10; i++) {
      await new Promise((r) => setTimeout(r, 16))
      f('pointermove', 400 + i * 4, 900 - i * 30)
    }
    f('pointerup', 440, 600)
  })
  const released = await vp(page)
  expect(released.x).toBeCloseTo(start.x, 0) // stays centred
  expect(released.y).toBeLessThan(start.y)
  await page.waitForTimeout(700)
  expect((await vp(page)).y).toBeLessThan(released.y) // momentum

  // can't scroll above the first page
  await page.mouse.move(400, 600)
  for (let i = 0; i < 20; i++) await page.mouse.wheel(0, -500)
  await expect.poll(async () => (await vp(page)).y).toBeCloseTo(start.y, 0)

  // drag the scrollbar to the end → last page
  const thumb = page.getByTestId('doc-scrollbar')
  const b = (await thumb.boundingBox())!
  await page.mouse.move(b.x + 3, b.y + 10)
  await page.mouse.down()
  await page.mouse.move(b.x + 3, 1170, { steps: 8 })
  await page.mouse.up()
  await expect(page.getByTestId('page-input')).toHaveValue('5')
})

test('toolbar: fixed sections, one Pen with type picker, editable sizes & palette, settings popover on screen', async ({ page }) => {
  await page.setViewportSize({ width: 820, height: 1180 }) // iPad portrait: the case that hid settings before
  await freshApp(page, '/workspace')
  await page.getByRole('button', { name: 'New board' }).first().click()
  await expect(page.getByTestId('editor')).toHaveAttribute('data-ready', 'true')
  const bar = page.getByTestId('main-toolbar')

  // Settings button is always reachable and its popover opens ON SCREEN
  await expect(page.getByTestId('toolbar-settings-button')).toBeInViewport()
  await page.getByTestId('toolbar-settings-button').click()
  await expect(page.getByTestId('toolbar-settings')).toBeInViewport()
  await page.getByRole('switch', { name: 'Show Connector' }).click()
  await expect(bar.getByRole('button', { name: /Connector/ })).toHaveCount(0)
  await page.keyboard.press('Escape')

  // Switching tools never moves the undo/settings section
  const before = await page.getByTestId('toolbar-settings-button').boundingBox()
  await bar.getByRole('button', { name: 'Eraser (E)' }).click()
  await bar.getByRole('button', { name: 'Text (T)' }).click()
  const after = await page.getByTestId('toolbar-settings-button').boundingBox()
  expect(after!.x).toBe(before!.x)

  // One Pen button; tapping it again opens the type picker
  await page.getByTestId('pen-button').click()
  await expect(page.getByTestId('canvas')).toHaveAttribute('data-tool', 'fountain')
  await page.getByTestId('pen-button').click()
  await page.getByRole('button', { name: /Brush pen/ }).last().click()
  await expect(page.getByTestId('canvas')).toHaveAttribute('data-tool', 'brush')

  // Size slot: tap selected slot again → slider adjusts that slot
  await page.getByTestId('size-slot-1').click()
  await page.getByTestId('size-slot-1').click()
  await expect(page.getByTestId('size-editor')).toBeInViewport()
  await page.getByLabel('Adjust size 2').fill('10')
  await expect(page.getByTestId('size-slot-1')).toHaveAttribute('aria-label', 'Size 2 (10.0)')
  await page.keyboard.press('Escape')

  // Add a colour to the palette with the in-app picker
  const count = await page.getByTestId('palette').getByRole('button', { name: /^Colour/ }).count()
  await page.getByTestId('add-colour').click()
  await expect(page.getByTestId('color-editor')).toBeInViewport()
  await page.getByLabel('Hex colour').fill('#f4a3c0')
  await page.getByTestId('colour-save').click()
  await expect(page.getByTestId('palette').getByRole('button', { name: /^Colour/ })).toHaveCount(count + 1)
  await expect(page.getByRole('button', { name: 'Colour #f4a3c0', exact: true })).toHaveAttribute('aria-pressed', 'true')
})
