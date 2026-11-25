import { expect, test } from '@playwright/test'
import { readFileSync } from 'node:fs'
import { freshApp } from './helpers'

/* Several files picked at once: a list, imported one after another; a file that isn't supported is skipped. */
test('import several files at once', async ({ page }) => {
  await page.setViewportSize({ width: 1180, height: 820 })
  await freshApp(page, '/documents')
  await page.getByTestId('import-pdf').click()
  const fc = page.waitForEvent('filechooser')
  await page.getByTestId('choose-pdf').click()
  const chooser = await fc
  expect(chooser.isMultiple()).toBe(true)
  await chooser.setFiles([
    { name: 'Week A.pdf', mimeType: 'application/pdf', buffer: readFileSync('e2e/fixtures/planner.pdf') },
    { name: 'Week B.pdf', mimeType: 'application/pdf', buffer: readFileSync('e2e/fixtures/planner.pdf') },
    { name: 'notes.txt', mimeType: 'text/plain', buffer: Buffer.from('hi') },
  ])
  const list = page.getByTestId('import-list')
  await expect(list.locator('li')).toHaveCount(3)
  await expect(list).toContainText('Not a PDF')
  await expect(page.getByTestId('import-all')).toHaveText('Import 2 files')
  await page.getByTestId('import-all').click()
  await expect(page.getByTestId('import-done')).toBeVisible({ timeout: 20000 })
  await expect(list).toContainText('Imported')
  const titles = await page.evaluate(async () => {
    const req = indexedDB.open('orbit')
    const db: IDBDatabase = await new Promise((r) => (req.onsuccess = () => r(req.result)))
    const tx = db.transaction('documents')
    const all: Array<{ fileName?: string }> = await new Promise((r) => {
      const q = tx.objectStore('documents').getAll()
      q.onsuccess = () => r(q.result)
    })
    return all.map((d) => d.fileName).sort()
  })
  expect(titles).toEqual(['Week A.pdf', 'Week B.pdf'])
})
