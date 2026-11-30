import { expect, test } from '@playwright/test'
import { readFileSync } from 'node:fs'
import { freshApp } from './helpers'

/* The Orbit file: a PDF every app opens (pages + annotations), with Orbit's data inside; Orbit opens it editable. */
test('export an Orbit file and import it back fully editable', async ({ page }) => {
  await page.setViewportSize({ width: 1180, height: 820 })
  await freshApp(page, '/documents')
  const pdf = readFileSync('e2e/fixtures/planner.pdf')
  await page.getByTestId('import-pdf').click()
  const fc = page.waitForEvent('filechooser')
  await page.getByTestId('choose-pdf').click()
  await (await fc).setFiles([{ name: 'Lecture.pdf', mimeType: 'application/pdf', buffer: pdf }])
  await page.getByTestId('import-confirm').click()
  await expect(page).toHaveURL(/#\/doc\//)
  // two items on page 1 (a stroke and a text box), then export → import
  const result = await page.evaluate(async () => {
    const { db } = await import('/src/db/db.ts' as string)
    const of = await import('/src/import/orbitFile.ts' as string)
    const doc = (await db.documents.toArray())[0]
    const owner = `${doc.id}:${doc.pages[0].id}`
    const now = new Date().toISOString()
    await db.canvasObjects.bulkAdd([
      { id: 'o1', ownerId: owner, type: 'stroke', x: 10, y: 10, width: 100, height: 20, rotation: 0, z: 1, locked: false, data: { tool: 'pen', color: '#ff0000', size: 2, points: [0, 0, 0.5, 100, 20, 0.5] }, createdAt: now, updatedAt: now },
      { id: 'o2', ownerId: owner, type: 'text', x: 40, y: 80, width: 200, height: 40, rotation: 0, z: 2, locked: false, data: { text: 'Hello Orbit', fontSize: 18, color: '#111111' }, createdAt: now, updatedAt: now },
    ])
    const file: File = await of.exportOrbitPdf(doc, { files: await db.files.toArray(), boards: [], documents: [doc], stickers: [] })
    const head = new TextDecoder().decode(new Uint8Array(await file.slice(0, 5).arrayBuffer()))
    const bundle = await of.readOrbitBundle(file)
    const copy = await of.importOrbitBundle(bundle)
    const objs = await db.canvasObjects.where('ownerId').equals(`${copy.id}:${copy.pages[0].id}`).toArray()
    const f = copy.fileId ? await db.files.get(copy.fileId) : null
    return { name: file.name, head, pages: copy.pages.length, objs: objs.map((o: { type: string }) => o.type).sort(), hasPdf: !!f && f.size > 1000, newId: copy.id !== doc.id }
  })
  expect(result.name).toMatch(/\.orbit\.pdf$/)
  expect(result.head).toBe('%PDF-')
  expect(result.pages).toBe(5)
  expect(result.objs).toEqual(['stroke', 'text'])
  expect(result.hasPdf).toBe(true)
  expect(result.newId).toBe(true)
})

/* A very long stroke (hundreds of thousands of points) exported without "Maximum call stack size exceeded". */
test('exports a huge stroke without overflowing the stack', async ({ page }) => {
  await page.setViewportSize({ width: 1180, height: 820 })
  await freshApp(page, '/documents')
  const pdf = readFileSync('e2e/fixtures/planner.pdf')
  await page.getByTestId('import-pdf').click()
  const fc = page.waitForEvent('filechooser')
  await page.getByTestId('choose-pdf').click()
  await (await fc).setFiles([{ name: 'Big.pdf', mimeType: 'application/pdf', buffer: pdf }])
  await page.getByTestId('import-confirm').click()
  await expect(page).toHaveURL(/#\/doc\//)
  const out = await page.evaluate(async () => {
    const { db } = await import('/src/db/db.ts' as string)
    const ex = await import('/src/pdf/export.ts' as string)
    const doc = (await db.documents.toArray())[0]
    const owner = `${doc.id}:${doc.pages[0].id}`
    const now = new Date().toISOString()
    const points: number[] = []
    for (let i = 0; i < 200000; i++) points.push((i * 0.37) % 500, 50 + Math.sin(i / 30) * 40 + (i % 7), 0.5)
    for (const tool of ['pen', 'highlighter']) {
      await db.canvasObjects.add({ id: 'big-' + tool, ownerId: owner, type: 'stroke', x: 0, y: 0, width: 500, height: 200, rotation: 0, z: 1, locked: false, data: { tool, color: '#2244ff', size: 3, points }, createdAt: now, updatedAt: now })
    }
    try {
      const bytes = await ex.exportDocumentPdf(doc, { files: await db.files.toArray(), boards: [], documents: [doc], stickers: [] }, { mode: 'vector', annotations: true, background: true })
      return { ok: true, size: (bytes as Uint8Array).length ?? 0 }
    } catch (e) {
      return { ok: false, err: String(e) }
    }
  })
  expect(out.err ?? '').toBe('')
  expect(out.ok).toBe(true)
})
