import { expect, test } from '@playwright/test'
import { readFileSync } from 'node:fs'
import { freshApp } from './helpers'

/* Library: folders are tiles (as on the iPad) with what's inside counted. */
test('folders show as tiles that count what is inside, lined up', async ({ page }) => {
  await page.setViewportSize({ width: 1180, height: 820 })
  await freshApp(page, '/documents')
  const pdf = readFileSync('e2e/fixtures/planner.pdf')
  await page.getByTestId('import-pdf').click()
  const fc = page.waitForEvent('filechooser')
  await page.getByTestId('choose-pdf').click()
  await (await fc).setFiles([
    { name: 'Autacoids.pdf', mimeType: 'application/pdf', buffer: pdf },
    { name: 'Fractures.pdf', mimeType: 'application/pdf', buffer: pdf },
    { name: 'Heat.pdf', mimeType: 'application/pdf', buffer: pdf },
    { name: 'Loose.pdf', mimeType: 'application/pdf', buffer: pdf },
  ])
  await page.getByTestId('import-all').click()
  await page.getByTestId('import-done').click()
  await page.evaluate(async () => {
    const f = await import('/src/features/folders/folders.tsx' as string)
    const { db } = await import('/src/db/db.ts' as string)
    const folder = await f.createFolder('Y1', undefined, '#5e5ce6')
    await f.createFolder('Before', undefined, '#0a84ff')
    const docs = await db.documents.toArray()
    for (const d of docs) if (d.fileName !== 'Loose.pdf') await db.documents.update(d.id, { folderId: folder.id })
  })
  const cards = page.getByTestId('folder-card')
  await expect(cards).toHaveCount(2)
  await expect(cards.filter({ hasText: 'Y1' })).toContainText('3 notebooks')
  await expect(cards.filter({ hasText: 'Before' })).toContainText('0 notebooks')
  // the folder tiles line up in their row
  const boxes = await cards.evaluateAll((els) => els.map((e) => Math.round(e.getBoundingClientRect().top)))
  await page.waitForTimeout(800)
  await page.screenshot({ path: 'test-results/folder-pocket.png' })
  expect(new Set(boxes).size).toBe(1)
})
