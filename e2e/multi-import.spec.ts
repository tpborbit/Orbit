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
    { name: 'notes.xyz', mimeType: 'application/octet-stream', buffer: Buffer.from('hi') },
  ])
  const list = page.getByTestId('import-list')
  await expect(list.locator('li')).toHaveCount(3)
  await expect(list).toContainText('Not a Samut, PDF')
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

async function png(page: import('@playwright/test').Page) {
  const b64 = await page.evaluate(async () => {
    const c = document.createElement('canvas')
    c.width = 300
    c.height = 200
    c.getContext('2d')!.fillRect(0, 0, 300, 200)
    const b = await new Promise<Blob>((r) => c.toBlob((x) => r(x!), 'image/png'))
    return btoa(String.fromCharCode(...new Uint8Array(await b.arrayBuffer())))
  })
  return Buffer.from(b64, 'base64')
}

test('pictures import as a notebook: one page per picture', async ({ page }) => {
  await page.setViewportSize({ width: 1180, height: 820 })
  await freshApp(page, '/documents')
  const img = await png(page)
  await page.getByTestId('import-pdf').click()
  const fc = page.waitForEvent('filechooser')
  await page.getByTestId('choose-pdf').click()
  await (await fc).setFiles([
    { name: 'Board 1.png', mimeType: 'image/png', buffer: img },
    { name: 'Board 2.png', mimeType: 'image/png', buffer: img },
    { name: 'Board 3.png', mimeType: 'image/png', buffer: img },
  ])
  await expect(page.getByTestId('pictures-as')).toHaveValue('one')
  await expect(page.getByTestId('import-all')).toHaveText('Import 3 files')
  await page.getByTestId('import-all').click()
  await expect(page.getByTestId('import-done')).toBeVisible({ timeout: 20000 })
  const docs = await page.evaluate(async () => {
    const req = indexedDB.open('orbit')
    const db: IDBDatabase = await new Promise((r) => (req.onsuccess = () => r(req.result)))
    const all: Array<{ title: string; pages: unknown[] }> = await new Promise((r) => {
      const q = db.transaction('documents').objectStore('documents').getAll()
      q.onsuccess = () => r(q.result)
    })
    return all.map((d) => ({ title: d.title, pages: d.pages.length }))
  })
  expect(docs).toEqual([{ title: 'Board 1 + 2 more', pages: 3 }])
})

test('several files opened in Samut together: one question, all go into the notebook', async ({ page }) => {
  await page.setViewportSize({ width: 1180, height: 820 })
  await freshApp(page, '/documents')
  await page.evaluate(async () => {
    const mk = async (name: string) => {
      const c = document.createElement('canvas')
      c.width = 200
      c.height = 100
      c.getContext('2d')!.fillRect(0, 0, 200, 100)
      return new File([await new Promise<Blob>((r) => c.toBlob((b) => r(b!), 'image/png'))], name, { type: 'image/png' })
    }
    const m = await import('/src/features/share/SharedPage.tsx' as string)
    // "Open in Orbit" with several selected: they arrive one by one
    for (const n of ['A.png', 'B.png']) await m.openSharedFile(await mk(n))
  })
  await expect(page.getByTestId('incoming-dialog')).toBeVisible()
  await expect(page.getByTestId('incoming-files').locator('li')).toHaveCount(2)
  await page.getByTestId('incoming-go').click()
  await expect(page).toHaveURL(/#\/doc\//)
  const pages = await page.evaluate(async () => {
    const req = indexedDB.open('orbit')
    const db: IDBDatabase = await new Promise((r) => (req.onsuccess = () => r(req.result)))
    const all: Array<{ pages: unknown[] }> = await new Promise((r) => {
      const q = db.transaction('documents').objectStore('documents').getAll()
      q.onsuccess = () => r(q.result)
    })
    return all.map((d) => d.pages.length)
  })
  expect(pages).toEqual([2])
})

test('Word and PowerPoint files come in with the others; a broken one says so and the rest go on', async ({ page }) => {
  await page.setViewportSize({ width: 1180, height: 820 })
  await freshApp(page, '/documents')
  await page.getByTestId('import-pdf').click()
  const fc = page.waitForEvent('filechooser')
  await page.getByTestId('choose-pdf').click()
  await (await fc).setFiles([
    { name: 'Lecture.pptx', mimeType: 'application/vnd.openxmlformats-officedocument.presentationml.presentation', buffer: readFileSync('e2e/fixtures/thai.pptx') },
    { name: 'Report.docx', mimeType: 'application/vnd.openxmlformats-officedocument.wordprocessingml.document', buffer: Buffer.from('PK') },
  ])
  await expect(page.getByTestId('import-all')).toHaveText('Import 2 files')
  await page.getByTestId('import-all').click()
  await expect(page.getByTestId('import-done')).toBeVisible({ timeout: 20000 })
  await expect(page.getByTestId('import-list')).toContainText('save it as PDF')
  await expect(page.getByTestId('import-list')).toContainText('Imported')
})

/* A .txt file becomes a PDF notebook; importing the same name twice keeps both (the second is "… (2)"). */
test('.txt imports as a PDF, and a same-name file comes in as its own copy', async ({ page }) => {
  await page.setViewportSize({ width: 1180, height: 820 })
  await freshApp(page, '/documents')
  const text = Array.from({ length: 90 }, (_, i) => `Line ${i + 1}: the quick brown fox jumps over the lazy dog — สวัสดี`).join('\n')
  for (let round = 0; round < 2; round++) {
    await page.getByTestId('import-pdf').click()
    const fc = page.waitForEvent('filechooser')
    await page.getByTestId('choose-pdf').click()
    await (await fc).setFiles([
      { name: 'Notes.txt', mimeType: 'text/plain', buffer: Buffer.from(text) },
      { name: 'Other.txt', mimeType: 'text/plain', buffer: Buffer.from('short') },
    ])
    await page.getByTestId('import-all').click()
    await expect(page.getByTestId('import-done')).toBeVisible({ timeout: 20000 })
    await page.keyboard.press('Escape')
  }
  const docs = await page.evaluate(async () => {
    const { db } = await import('/src/db/db.ts' as string)
    return (await db.documents.toArray()).map((d: { title: string; pages: unknown[] }) => ({ t: d.title, n: d.pages.length }))
  })
  const titles = docs.map((d: { t: string }) => d.t).sort()
  expect(titles).toEqual(['Notes', 'Notes (2)', 'Other', 'Other (2)'])
  expect(docs.find((d: { t: string }) => d.t === 'Notes')!.n).toBeGreaterThanOrEqual(2)
})
