import { expect, test, type Page } from '@playwright/test'
import { freshApp, installPointer } from './helpers'

// iPad Safari lacks ReadableStream async iteration, which pdf.js uses to read page text.
// Remove it here to reproduce that environment in Chromium.
test.beforeEach(async ({ page }) => {
  await page.addInitScript(() => {
    const p = ReadableStream.prototype as unknown as Record<PropertyKey, unknown>
    delete p[Symbol.asyncIterator]
    delete p.values
  })
})

const toClient = (page: Page, x: number, y: number) =>
  page.evaluate(([x, y]) => (window as unknown as { __toClient: (a: number, b: number, c: number) => number[] }).__toClient(0, x, y), [x, y] as const)

test('Safari-like browser: PDF text can be selected and searched', async ({ page }) => {
  await freshApp(page, '/documents')
  await page.getByTestId('import-pdf').click()
  const fc = page.waitForEvent('filechooser')
  await page.getByTestId('choose-pdf').click()
  await (await fc).setFiles('e2e/fixtures/planner.pdf')
  await page.getByTestId('import-confirm').click()
  await expect(page.getByTestId('editor')).toHaveAttribute('data-ready', 'true')
  await installPointer(page)

  const [x, y] = await toClient(page, 85, 80)
  // the page's text loads in the background: hold again until it can be selected
  await expect(async () => {
    await page.evaluate(([x, y]) => {
      const els = document.querySelectorAll('[data-testid=canvas] canvas')
      const el = els[els.length - 1]
      el.dispatchEvent(new PointerEvent('pointerdown', { bubbles: true, pointerId: 3, pointerType: 'touch', clientX: x, clientY: y, buttons: 1 }))
    }, [x, y] as const)
    await page.waitForTimeout(700)
    await page.evaluate(([x, y]) => {
      const els = document.querySelectorAll('[data-testid=canvas] canvas')
      els[els.length - 1].dispatchEvent(new PointerEvent('pointerup', { bubbles: true, pointerId: 3, pointerType: 'touch', clientX: x, clientY: y }))
    }, [x, y] as const)
    await expect(page.getByTestId('text-sel-menu')).toBeVisible({ timeout: 1500 })
  }).toPass({ timeout: 20_000 })
  await expect(page.getByText(/no selectable text/)).toHaveCount(0)

  await page.keyboard.press('Escape')
  await page.getByTestId('doc-search-button').click()
  await page.getByTestId('doc-search-input').fill('planner page')
  await expect(page.getByTestId('doc-search-status')).toHaveText('Found on 5 pages')
})
