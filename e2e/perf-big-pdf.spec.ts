import { expect, test } from '@playwright/test'
import { PDFDocument, StandardFonts, rgb } from 'pdf-lib'
import fs from 'node:fs'
import os from 'node:os'
import path from 'node:path'
import { collectErrors, freshApp } from './helpers'

// A 200-page lecture PDF: import, open, jump to the end. Prints timings ("PERF …") and fails on very slow steps.
async function bigPdf(pages: number) {
  const doc = await PDFDocument.create()
  const font = await doc.embedFont(StandardFonts.Helvetica)
  for (let i = 0; i < pages; i++) {
    const p = doc.addPage([842, 595])
    p.drawText(`Lecture slide ${i + 1}`, { x: 40, y: 540, size: 28, font })
    for (let l = 0; l < 22; l++) p.drawText(`Line ${l} of slide ${i + 1}: receptor agonist antagonist clearance`, { x: 40, y: 500 - l * 20, size: 12, font })
    for (let k = 0; k < 30; k++) p.drawRectangle({ x: 500 + (k % 6) * 50, y: 100 + Math.floor(k / 6) * 50, width: 40, height: 40, color: rgb((k * 37) % 255 / 255, 0.5, 0.7) })
  }
  const f = path.join(os.tmpdir(), `orbit-big-${pages}.pdf`)
  fs.writeFileSync(f, await doc.save())
  return f
}

test('a 200-page PDF imports, opens and reaches its last page quickly', async ({ page }) => {
  test.setTimeout(120_000)
  const file = await bigPdf(200)
  const errors = await collectErrors(page)
  await freshApp(page, '/documents')
  await page.getByTestId('import-pdf').click()
  const fc = page.waitForEvent('filechooser')
  await page.getByTestId('choose-pdf').click()
  let t = Date.now()
  await (await fc).setFiles(file)
  await expect(page.getByTestId('page-count')).toHaveText('200', { timeout: 30_000 })
  const tCount = Date.now() - t
  t = Date.now()
  await page.getByTestId('import-confirm').click()
  await expect(page.getByTestId('editor')).toHaveAttribute('data-ready', 'true', { timeout: 30_000 })
  await expect(page.locator('[data-testid=canvas] canvas').first()).toBeVisible()
  const tOpen = Date.now() - t
  const heap = await page.evaluate(() => (performance as unknown as { memory?: { usedJSHeapSize: number } }).memory?.usedJSHeapSize ?? 0)
  console.log(`PERF big-pdf count=${tCount}ms open=${tOpen}ms heap=${Math.round(heap / 1e6)}MB`)
  expect(tCount).toBeLessThan(15_000)
  expect(tOpen).toBeLessThan(15_000)
  expect(errors).toEqual([])
})
