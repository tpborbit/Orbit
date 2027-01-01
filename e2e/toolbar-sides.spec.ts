import { expect, test, type Page } from '@playwright/test'
import { freshApp, installPointer } from './helpers'

const SHOTS = process.env.SHOTS

async function newNotebook(page: Page) {
  await freshApp(page, '/documents')
  await page.getByRole('button', { name: 'New notebook' }).first().click()
  await page.getByRole('button', { name: 'Create' }).click()
  await expect(page.getByTestId('editor')).toHaveAttribute('data-ready', 'true')
}
const box = async (page: Page, id: string) => (await page.getByTestId(id).boundingBox())!
const pageTopLeft = (page: Page) => page.evaluate(() => (window as unknown as { __toClient: (s: number, x: number, y: number) => number[] }).__toClient(0, 0, 0))

test.describe('iPad', () => {
  test.use({ viewport: { width: 1180, height: 820 } })

  test('tap the grip to put the toolbar on each side; page and popovers stay clear of it; remembered', async ({ page }) => {
    await newNotebook(page)
    await installPointer(page)
    for (const side of ['Left', 'Right', 'Bottom', 'Top'] as const) {
      await page.getByTestId('toolbar-grip').click()
      await page.getByRole('menuitemradio', { name: side }).click()
      await expect(page.getByTestId('main-toolbar')).toHaveAttribute('data-side', side.toLowerCase())
      await page.waitForTimeout(300)
      const bar = await box(page, 'main-toolbar')
      const ed = await box(page, 'editor')
      if (side === 'Left') expect(bar.x).toBeLessThan(ed.x + 20)
      if (side === 'Right') expect(bar.x + bar.width).toBeGreaterThan(ed.x + ed.width - 20)
      if (side === 'Bottom') expect(bar.y + bar.height).toBeGreaterThan(ed.y + ed.height - 20)
      if (side === 'Top') expect(bar.y).toBeLessThan(ed.y + 140)
      // vertical bars are tall and thin; horizontal ones wide and short
      if (side === 'Left' || side === 'Right') expect(bar.height).toBeGreaterThan(bar.width)
      else expect(bar.width).toBeGreaterThan(bar.height)
      // the pen popover opens away from the edge
      await page.getByTestId('pen-button').click() // already the pen → opens pen types
      const pop = page.getByText('Pen type', { exact: false }).first()
      if (await pop.isVisible()) {
        const p = (await pop.boundingBox())!
        if (side === 'Left') expect(p.x).toBeGreaterThan(bar.x + bar.width - 1)
        if (side === 'Right') expect(p.x).toBeLessThan(bar.x)
        if (side === 'Bottom') expect(p.y).toBeLessThan(bar.y)
        await page.keyboard.press('Escape')
      }
      if (SHOTS) await page.screenshot({ path: `${SHOTS}/tb-ipad-${side}.png` })
    }
    // remembered on this device after reload
    await page.getByTestId('toolbar-grip').click()
    await page.getByRole('menuitemradio', { name: 'Left' }).click()
    await page.reload()
    await expect(page.getByTestId('main-toolbar')).toHaveAttribute('data-side', 'left')
    // the page starts to the right of the left toolbar
    await expect(page.getByTestId('editor')).toHaveAttribute('data-ready', 'true')
    await installPointer(page)
    const bar = await box(page, 'main-toolbar')
    const [x] = await pageTopLeft(page)
    expect(x).toBeGreaterThanOrEqual(bar.x + bar.width - 2)
  })

  test('drag the grip to a side: drop zones show, toolbar snaps to the nearest side', async ({ page }) => {
    await newNotebook(page)
    const g = await box(page, 'toolbar-grip')
    const ed = await box(page, 'editor')
    await page.mouse.move(g.x + g.width / 2, g.y + g.height / 2)
    await page.mouse.down()
    await page.mouse.move(ed.x + ed.width - 30, ed.y + ed.height / 2, { steps: 8 })
    await expect(page.getByTestId('toolbar-drop-zones')).toBeVisible()
    await expect(page.locator('[data-zone=right][data-active]')).toHaveCount(1)
    await page.mouse.up()
    await expect(page.getByTestId('main-toolbar')).toHaveAttribute('data-side', 'right')
    await expect(page.getByTestId('toolbar-drop-zones')).toHaveCount(0)
    // drag to the bottom
    const g2 = await box(page, 'toolbar-grip')
    await page.mouse.move(g2.x + g2.width / 2, g2.y + g2.height / 2)
    await page.mouse.down()
    await page.mouse.move(ed.x + ed.width / 2, ed.y + ed.height - 20, { steps: 8 })
    await page.mouse.up()
    await expect(page.getByTestId('main-toolbar')).toHaveAttribute('data-side', 'bottom')
  })

  test('vertical toolbar: colours, sizes and other tool options still work', async ({ page }) => {
    await newNotebook(page)
    await page.getByTestId('toolbar-grip').click()
    await page.getByRole('menuitemradio', { name: 'Right' }).click()
    const bar = page.getByTestId('main-toolbar')
    // pick a colour and a size from the vertical palette
    const colours = bar.getByTestId('palette-colour')
    await colours.nth(1).click()
    await expect(colours.nth(1)).toHaveAttribute('aria-pressed', 'true')
    await bar.getByTestId('size-slot-2').click()
    await expect(bar.getByTestId('size-slot-2')).toHaveAttribute('aria-pressed', 'true')
    // colour panel opens to the left of a right-side bar
    await bar.getByTestId('add-colour').click()
    const panel = (await page.getByTestId('palette-panel').boundingBox())!
    expect(panel.x + panel.width).toBeLessThanOrEqual((await bar.boundingBox())!.x + 1)
    await page.keyboard.press('Escape')
    // eraser options live behind an options button
    await page.keyboard.press('e')
    await bar.getByTestId('tool-options-button').click()
    await expect(page.getByRole('radio', { name: 'Partial' })).toBeVisible()
    await page.getByRole('radio', { name: 'Partial' }).click()
    await expect(page.getByRole('radio', { name: 'Partial' })).toHaveAttribute('aria-checked', 'true')
  })

  test('left/right on a short screen: tools scroll on their own; colours, sizes and undo stay visible', async ({ page }) => {
    await page.setViewportSize({ width: 1180, height: 820 })
    await newNotebook(page)
    await page.getByTestId('toolbar-grip').click()
    await page.getByRole('menuitemradio', { name: 'Left' }).click()
    const bar = page.getByTestId('main-toolbar')
    const tools = bar.getByTestId('toolbar-tools')
    await expect(tools).toHaveAttribute('data-scrollable', 'true')
    // whole bar does not need scrolling: the last controls are on screen
    for (const el of [bar.getByRole('button', { name: 'Undo' }), bar.getByTestId('toolbar-settings-button'), bar.getByTestId('size-slot-2'), bar.getByTestId('add-colour')]) {
      const b = (await el.boundingBox())!
      expect(b.y + b.height).toBeLessThanOrEqual(820)
      await expect(el).toBeInViewport()
    }
    expect(await bar.evaluate((e) => e.scrollHeight - e.clientHeight)).toBeLessThanOrEqual(1)
    // the tools segment scrolls by itself to the last tool
    const last = tools.locator('button').last()
    await expect(last).not.toBeInViewport({ ratio: 0.9 })
    await tools.evaluate((e) => (e.scrollTop = e.scrollHeight))
    await expect(last).toBeInViewport()
    if (SHOTS) await page.screenshot({ path: `${SHOTS}/tb-ipad-short-left.png` })
  })

  test('Settings → Toolbar position', async ({ page }) => {
    await freshApp(page, '/settings?section=bars')
    await page.getByRole('radiogroup', { name: 'Toolbar position' }).getByRole('radio', { name: 'Bottom' }).click()
    expect(await page.evaluate(() => localStorage.getItem('orbit-toolbar-side'))).toBe('bottom')
  })
})

test.describe('phone', () => {
  test.use({ viewport: { width: 384, height: 854 }, hasTouch: true, isMobile: true })

  test('bottom and left on a phone: bars fit the screen and the page clears them', async ({ page }) => {
    await newNotebook(page)
    for (const side of ['Bottom', 'Left'] as const) {
      await page.getByTestId('toolbar-grip').click()
      await page.getByRole('menuitemradio', { name: side }).click()
      await page.waitForTimeout(300)
      const bar = await box(page, 'main-toolbar')
      expect(bar.x).toBeGreaterThanOrEqual(0)
      expect(bar.x + bar.width).toBeLessThanOrEqual(384)
      expect(bar.y + bar.height).toBeLessThanOrEqual(854)
      await installPointer(page)
      const [x, y] = await pageTopLeft(page)
      if (side === 'Left') expect(x).toBeGreaterThanOrEqual(bar.x + bar.width - 2)
      if (side === 'Bottom') expect(y).toBeLessThan(bar.y)
      if (SHOTS) await page.screenshot({ path: `${SHOTS}/tb-phone-${side}.png` })
    }
  })
})
