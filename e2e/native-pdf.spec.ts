import { expect, test } from '@playwright/test'
import { freshApp } from './helpers'

/* iPad / Android app: PDF pages come from the device's PDF engine (faked here with
 * window.__orbitPdfMock), and Orbit falls back to pdf.js if that engine fails. */
async function importPdf(page: import('@playwright/test').Page) {
  await page.goto('/#/documents')
  await page.getByTestId('import-pdf').click()
  const fc = page.waitForEvent('filechooser')
  await page.getByTestId('choose-pdf').click()
  await (await fc).setFiles('e2e/fixtures/planner.pdf')
  await page.getByTestId('import-confirm').click()
  await expect(page.getByTestId('editor')).toHaveAttribute('data-ready', 'true')
}

test('in the apps, pages are drawn by the native PDF engine (PDF copied once)', async ({ page }) => {
  await page.addInitScript(() => {
    const w = window as unknown as Record<string, unknown>
    const calls: number[] = []
    w.__pdfCalls = calls
    w.__orbitPdfMock = {
      writes: 0,
      render: async (_f: string, index: number, scale: number) => {
        calls.push(index)
        const c = document.createElement('canvas')
        c.width = Math.round(612 * scale)
        c.height = Math.round(792 * scale)
        const g = c.getContext('2d')!
        g.fillStyle = '#ff00ff' // a colour pdf.js would never draw for this file
        g.fillRect(0, 0, c.width, c.height)
        return { url: c.toDataURL('image/png'), width: c.width, height: c.height }
      },
    }
  })
  await freshApp(page, '/documents')
  await importPdf(page)
  await expect.poll(() => page.evaluate(() => (window as unknown as { __pdfCalls: number[] }).__pdfCalls.length)).toBeGreaterThan(0)
  expect(await page.evaluate(() => (window as unknown as { __orbitPdfMock: { writes: number } }).__orbitPdfMock.writes)).toBe(1)
})

test('in the apps, a failing native PDF engine falls back to pdf.js and pages still show', async ({ page }) => {
  await page.addInitScript(() => {
    const w = window as unknown as Record<string, unknown>
    w.__orbitPdfMock = { writes: 0, render: async () => Promise.reject(new Error('engine down')) }
  })
  await freshApp(page, '/documents')
  await importPdf(page)
  await expect(page.locator('[data-testid="editor"] canvas').first()).toBeVisible()
  const thumbs = page.getByTestId('page-thumb')
  if (await thumbs.count()) await expect(thumbs.first().locator('img')).toBeVisible({ timeout: 10000 })
})
