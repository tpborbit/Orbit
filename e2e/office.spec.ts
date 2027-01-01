import path from 'node:path'
import { expect, test } from '@playwright/test'

/** Word and PowerPoint files become a PDF on the device (public/office), with text that can be found */
const file = (n: string) => path.join(process.cwd(), 'e2e/fixtures', n)
const WANT: [string, number, string][] = [
  ['thai.docx', 1, 'น้ำ ร่ำรวย'],
  ['thai.doc', 1, 'น้ำ ร่ำรวย'],
  ['thai.pptx', 3, 'เภสัชจลนศาสตร์'],
  ['selftest.docx', 1, ''],
  ['selftest.pptx', 1, ''],
]
test('Word and PowerPoint files come in as pages, Thai text included', async ({ page }) => {
  test.setTimeout(150_000)
  await page.goto('/')
  await page.evaluate(() => {
    const i = document.createElement('input')
    i.type = 'file'
    i.id = 'office-file'
    document.body.append(i)
  })
  for (const [name, pages, text] of WANT) {
    await page.setInputFiles('#office-file', file(name))
    const got = await page.evaluate(async (text) => {
      const f = (document.getElementById('office-file') as HTMLInputElement).files![0]
      const { importAnyFile } = await import(/* @vite-ignore */ '/src/pdf/ImportDialog.tsx' as string)
      const { db } = await import(/* @vite-ignore */ '/src/db/db.ts' as string)
      const { officeToPdf } = await import(/* @vite-ignore */ '/src/import/office.ts' as string)
      const t = performance.now()
      const pdf: File = await officeToPdf(f)
      const ms = Math.round(performance.now() - t)
      const { doc } = await importAnyFile(f)
      const { searchPdf } = await import(/* @vite-ignore */ '/src/pdf/search.ts' as string)
      const kept = (doc.pages as unknown[]).length
      const hits = text ? ((await searchPdf(doc.fileId, doc.pages.map((_: unknown, i: number) => i), text)) as unknown[]).length : 1
      return { ms, kb: Math.round(pdf.size / 1024), head: (await pdf.slice(0, 4).text()) as string, kept, hits }
    }, text)
    console.log(name, JSON.stringify(got))
    expect(got.head).toBe('%PDF')
    expect(got.kept).toBeGreaterThanOrEqual(pages)
    expect(got.hits).toBeGreaterThan(0)
  }
})
test('a broken Word file says what to do', async ({ page }) => {
  await page.goto('/')
  const said = await page.evaluate(async () => {
    const { officeToPdf } = await import(/* @vite-ignore */ '/src/import/office.ts' as string)
    return officeToPdf(new File(['not a document'], 'broken.docx')).then(() => 'opened', (e: Error) => e.message)
  })
  expect(said).toMatch(/save it as PDF/)
})
