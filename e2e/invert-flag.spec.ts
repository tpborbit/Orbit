import fs from 'fs'
import path from 'path'
import os from 'os'
import zlib from 'zlib'
import { PDFDocument, StandardFonts, rgb } from 'pdf-lib'
import { expect, test, type Page } from '@playwright/test'
import { freshApp, table } from './helpers'

type Doc = { id: string; title: string; invert?: boolean; pages: Array<{ id: string; flagged?: boolean }> }

/** A valid solid dark-green PNG, n×n pixels (inverting it would make it light green). */
function redPng(n: number) {
  const crcTable = Array.from({ length: 256 }, (_, k) => {
    let c = k
    for (let i = 0; i < 8; i++) c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1
    return c >>> 0
  })
  const crc = (buf: Buffer) => {
    let c = 0xffffffff
    for (const b of buf) c = crcTable[(c ^ b) & 0xff] ^ (c >>> 8)
    return (c ^ 0xffffffff) >>> 0
  }
  const chunk = (type: string, data: Buffer) => {
    const len = Buffer.alloc(4)
    len.writeUInt32BE(data.length)
    const td = Buffer.concat([Buffer.from(type), data])
    const c = Buffer.alloc(4)
    c.writeUInt32BE(crc(td))
    return Buffer.concat([len, td, c])
  }
  const ihdr = Buffer.alloc(13)
  ihdr.writeUInt32BE(n, 0)
  ihdr.writeUInt32BE(n, 4)
  ihdr[8] = 8 // bit depth
  ihdr[9] = 2 // RGB
  const rows = Buffer.concat(Array.from({ length: n }, () => Buffer.concat([Buffer.from([0]), Buffer.from(Array.from({ length: n }, () => [40, 120, 40]).flat())])))
  return Buffer.concat([Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]), chunk('IHDR', ihdr), chunk('IDAT', zlib.deflateSync(rows)), chunk('IEND', Buffer.alloc(0))])
}

/** A PDF page with black text and a solid red picture (a PNG image) in the top-left area. */
async function makePdf() {
  const pdf = await PDFDocument.create()
  const page = pdf.addPage([595, 842])
  const font = await pdf.embedFont(StandardFonts.Helvetica)
  page.drawText('Lecture notes', { x: 60, y: 760, size: 28, font, color: rgb(0, 0, 0) })
  const img = await pdf.embedPng(redPng(8))
  page.drawImage(img, { x: 60, y: 450, width: 200, height: 200 })
  pdf.addPage([595, 842])
  const file = path.join(os.tmpdir(), `invert-${Date.now()}.pdf`)
  fs.writeFileSync(file, await pdf.save())
  return file
}

async function importFile(page: Page, file: string) {
  await page.goto('/#/documents')
  await page.getByTestId('import-pdf').click()
  const fc = page.waitForEvent('filechooser')
  await page.getByTestId('choose-pdf').click()
  await (await fc).setFiles(file)
  await page.getByTestId('import-confirm').click()
  await expect(page.getByTestId('editor')).toHaveAttribute('data-ready', 'true')
}

/** colour of the rendered page bitmap at a PDF point (x, y from the top-left) */
const pagePixel = (page: Page, x: number, y: number) =>
  page.evaluate(
    ([x, y]) => {
      const st = (window as unknown as { __orbit: { editor: () => { stage: () => { find: (s: string) => Array<{ image: () => HTMLCanvasElement; width: () => number }> } } } }).__orbit.editor().stage()
      const img = st.find('Image').find((n) => n.image() instanceof HTMLCanvasElement && n.width() > 500)
      if (!img) return null
      const c = img.image()
      const k = c.width / 595
      const d = c.getContext('2d')!.getImageData(Math.round(x * k), Math.round(y * k), 1, 1).data
      return [d[0], d[1], d[2]]
    },
    [x, y] as const,
  )

test('Invert colours: page turns dark, pictures keep their colours, setting is remembered', async ({ page }) => {
  await page.setViewportSize({ width: 1180, height: 1000 })
  await freshApp(page, '/documents')
  await importFile(page, await makePdf())
  await expect.poll(() => pagePixel(page, 400, 120)).toEqual([255, 255, 255]) // white paper
  expect(await pagePixel(page, 160, 292)).toEqual([40, 120, 40]) // the picture
  await page.getByRole('button', { name: 'Document options' }).click()
  await page.getByRole('button', { name: 'Invert colours' }).click()
  await expect.poll(async () => (await table<Doc>(page, 'documents'))[0].invert).toBe(true)
  await expect.poll(() => pagePixel(page, 400, 120)).toEqual([0, 0, 0]) // paper is now black
  // middle of the picture (y = 842 − 550): unchanged; inverted it would be ~[135, 215, 135]
  await expect.poll(() => pagePixel(page, 160, 292)).toEqual([40, 120, 40])
  // remembered after reload; switch back
  await page.reload()
  await expect(page.getByTestId('editor')).toHaveAttribute('data-ready', 'true')
  await expect.poll(() => pagePixel(page, 400, 120)).toEqual([0, 0, 0])
  await page.getByRole('button', { name: 'Document options' }).click()
  await page.getByRole('button', { name: 'Normal colours' }).click()
  await expect.poll(() => pagePixel(page, 400, 120)).toEqual([255, 255, 255])
})

test('flag pages and find them under Flagged pages in the library', async ({ page }) => {
  await page.setViewportSize({ width: 1180, height: 820 })
  await freshApp(page, '/documents')
  await importFile(page, 'e2e/fixtures/planner.pdf')
  await page.getByRole('button', { name: 'Page options' }).click()
  await page.getByRole('button', { name: 'Flag page' }).click()
  await expect(page.getByTestId('page-flag')).toHaveCount(1)
  // flag two more with multi-select
  await page.getByTestId('select-pages').click()
  const thumbs = page.getByTestId('page-thumb')
  await thumbs.nth(2).getByRole('button').first().click()
  await thumbs.nth(4).getByRole('button').first().click()
  await page.getByRole('button', { name: 'Flag selected pages' }).click()
  await expect(page.getByTestId('page-flag')).toHaveCount(3)
  const doc = (await table<Doc>(page, 'documents'))[0]
  expect(doc.pages.map((p) => !!p.flagged)).toEqual([true, false, true, false, true])

  await page.goto('/#/documents')
  await page.getByRole('button', { name: '⚑ Flagged pages' }).click()
  await expect(page.getByTestId('flagged-page')).toHaveCount(3)
  await page.getByRole('button', { name: /page 3$/ }).click()
  await expect(page).toHaveURL(new RegExp(`page=${doc.pages[2].id}`))
  await expect(page.getByTestId('page-input')).toHaveValue('3')
})
