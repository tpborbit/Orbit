import fs from 'fs'
import { PDFDocument } from 'pdf-lib'
import { expect, test, type Page } from '@playwright/test'
import { freshApp, installPointer, table } from './helpers'

type Doc = { id: string; pages: Array<{ id: string; width: number; height: number; source: { kind: string; index?: number; template?: string } }> }

async function openPlanner(page: Page) {
  await freshApp(page, '/documents')
  await page.getByTestId('import-pdf').click()
  const fc = page.waitForEvent('filechooser')
  await page.getByTestId('choose-pdf').click()
  await (await fc).setFiles('e2e/fixtures/planner.pdf')
  await page.getByTestId('import-confirm').click()
  await expect(page.getByTestId('editor')).toHaveAttribute('data-ready', 'true')
  await installPointer(page)
}
const openExport = async (page: Page) => {
  await page.getByRole('button', { name: 'Document options' }).click()
  await page.getByRole('button', { name: 'Export, share or print…' }).click()
  await expect(page.getByTestId('export-options')).toBeVisible()
  // (the Orbit file is chosen at first)
  await page.getByRole('radio', { name: 'PDF', exact: true }).click()
}
async function download(page: Page) {
  await page.getByTestId('export-run').click()
  await expect(page.getByTestId('export-ready')).toBeVisible()
  const dl = page.waitForEvent('download')
  await page.getByTestId('export-download').click()
  const d = await dl
  return { name: d.suggestedFilename(), bytes: fs.readFileSync((await d.path())!) }
}
/** number of text items pdf.js finds on a page of an exported PDF */
const textItems = (page: Page, bytes: Buffer, n: number) =>
  page.evaluate(
    async ([b64, n]) => {
      const pdfjs = await import(/* @vite-ignore */ '/node_modules/pdfjs-dist/legacy/build/pdf.mjs')
      pdfjs.GlobalWorkerOptions.workerSrc = '/node_modules/pdfjs-dist/legacy/build/pdf.worker.min.mjs'
      const d = await pdfjs.getDocument({ data: Uint8Array.from(atob(b64 as string), (c) => c.charCodeAt(0)) }).promise
      return (await (await d.getPage(n as number)).getTextContent()).items.length
    },
    [bytes.toString('base64'), n] as const,
  )

test('add pages: copy of this PDF page, before it, several at once; A5 landscape grid at the end', async ({ page }) => {
  await openPlanner(page)
  const [before] = await table<Doc>(page, 'documents')
  await page.getByRole('button', { name: 'Add page' }).click()
  await expect(page.getByTestId('add-pages')).toBeVisible()
  await page.getByRole('button', { name: 'Background Same as this' }).click()
  await expect(page.getByText(/clean copy of this page’s PDF background/)).toBeVisible()
  await page.getByRole('radio', { name: 'Before this page' }).click()
  await page.getByRole('button', { name: 'More pages' }).click()
  await page.getByTestId('add-pages-confirm').click()
  await expect.poll(async () => (await table<Doc>(page, 'documents'))[0].pages.length).toBe(7)
  let [doc] = await table<Doc>(page, 'documents')
  expect(doc.pages[0].source).toEqual(before.pages[0].source) // same PDF page, its own size
  expect(doc.pages[1].source).toEqual(before.pages[0].source)
  expect(doc.pages[2].id).toBe(before.pages[0].id) // inserted before

  await page.getByRole('button', { name: 'Add page' }).click()
  await page.getByRole('button', { name: 'Background Grid' }).click()
  await page.getByRole('radio', { name: /^A5/ }).click()
  await page.getByRole('radio', { name: 'Landscape' }).click()
  await page.getByRole('radio', { name: 'At the end' }).click()
  await page.getByTestId('add-pages-confirm').click()
  await expect.poll(async () => (await table<Doc>(page, 'documents'))[0].pages.length).toBe(8)
  ;[doc] = await table<Doc>(page, 'documents')
  const last = doc.pages[7]
  expect(last.source).toEqual({ kind: 'template', template: 'grid' })
  expect(Math.round(last.width)).toBe(595)
  expect(Math.round(last.height)).toBe(420)
})

test('export: page range, this page as PNG, annotations only / clean copy', async ({ page }) => {
  await openPlanner(page)
  // range "2-3" → a 2-page PDF
  await openExport(page)
  await page.getByRole('radio', { name: /Range/ }).click()
  await page.getByLabel('Page range').fill('9')
  await expect(page.getByTestId('export-run')).toBeDisabled() // only 5 pages
  await page.getByLabel('Page range').fill('2-3')
  let f = await download(page)
  expect(f.name).toMatch(/\(2 pages\)\.pdf$/)
  expect((await PDFDocument.load(f.bytes)).getPageCount()).toBe(2)
  expect(await textItems(page, f.bytes, 1)).toBeGreaterThan(0) // the PDF page text is there
  await page.getByTestId('export-close').click()

  // annotations only: same pages, no PDF background
  await openExport(page)
  await page.getByRole('radio', { name: /This page/ }).click()
  await page.getByLabel('Include page background').click()
  f = await download(page)
  expect(f.name).toMatch(/\(p\. 1\) \(annotations only\)\.pdf$/)
  expect(await textItems(page, f.bytes, 1)).toBe(0)
  await page.getByTestId('export-close').click()

  // both off is not allowed
  await openExport(page)
  await page.getByLabel('Include annotations').click()
  await page.getByLabel('Include page background').click()
  await expect(page.getByText('Turn on at least one.')).toBeVisible()
  await expect(page.getByTestId('export-run')).toBeDisabled()
  await page.getByLabel('Include page background').click()

  // this page as an image
  await page.getByRole('radio', { name: /This page/ }).click()
  await page.getByRole('radio', { name: 'Images (PNG)' }).click()
  f = await download(page)
  expect(f.name).toMatch(/page 1\.png$/)
  expect(f.bytes.subarray(1, 4).toString()).toBe('PNG')
  await expect(page.getByTestId('export-print')).toBeDisabled() // print is for PDFs
})

test('present: full-screen pages, arrows/taps change page, Esc leaves', async ({ page }) => {
  await openPlanner(page)
  await page.getByRole('button', { name: 'Document options' }).click()
  await page.getByRole('button', { name: 'Present' }).click()
  await expect(page.getByTestId('present')).toBeVisible()
  await expect(page.getByTestId('present-count')).toHaveText('1 / 5')
  await expect(page.getByTestId('present-page')).toBeVisible({ timeout: 15_000 })
  await page.keyboard.press('ArrowRight')
  await expect(page.getByTestId('present-count')).toHaveText('2 / 5')
  // finger tap on the left side goes back
  const vp = page.viewportSize()!
  await page.evaluate(([x, y]) => {
    const el = document.querySelector('[data-testid=present]')!
    el.dispatchEvent(new PointerEvent('pointerdown', { bubbles: true, pointerId: 4, pointerType: 'touch', clientX: x, clientY: y, buttons: 1 }))
    el.dispatchEvent(new PointerEvent('pointerup', { bubbles: true, pointerId: 4, pointerType: 'touch', clientX: x, clientY: y }))
  }, [vp.width * 0.1, vp.height / 2] as const)
  await expect(page.getByTestId('present-count')).toHaveText('1 / 5')
  await page.keyboard.press('Escape')
  await expect(page.getByTestId('present')).toHaveCount(0)

  // from Export: present just the chosen pages
  await openExport(page)
  await page.getByRole('radio', { name: /Range/ }).click()
  await page.getByLabel('Page range').fill('4-5')
  await page.getByTestId('export-present').click()
  await expect(page.getByTestId('present-count')).toHaveText('1 / 2')
  await page.getByTestId('present-close').click()
  await expect(page.getByTestId('present')).toHaveCount(0)
})
