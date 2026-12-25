// PDFs locked against changes (many lecture slides): never copied as scrambled, empty pages.
import { expect, it, vi } from 'vitest'
import { PDFDocument } from 'pdf-lib'
const ios = { on: false }
const unlockPdf = vi.fn(async () => {
  const d = await PDFDocument.create()
  d.addPage([300, 200])
  return { data: await d.saveAsBase64() }
})
vi.mock('../native', () => ({
  get isIosApp() {
    return ios.on
  },
  OrbitNative: { unlockPdf },
}))
const { ProtectedPdf, loadPdf } = await import('./loadPdf')

/** one page, "Beta blockers", opens without a password but can't be changed (AES, owner password only) */
const LOCKED =
  'JVBERi0xLjcKJb/3ov4KMSAwIG9iago8PCAvUGFnZXMgMyAwIFIgL1R5cGUgL0NhdGFsb2cgPj4KZW5kb2JqCjIgMCBvYmoKPDwgL1R5cGUgL09ialN0bSAvTGVuZ3RoIDM2OCAvRmlsdGVyIC9GbGF0ZURlY29kZSAvTiA0IC9GaXJzdCAyMSA+PgpzdHJlYW0KHS3COj1yXWn8tq6RSSJn0H3he7tNXnrZn7wXw74TWbwbJSrHRHsvvyzt+bUnwUTPViklEhnTZ08IZkRgtwSGWiYbT1M9FJEOe918JvlcYfPKiqpF8/j4zTULLIyLzPSZkEZLLl6TRaXivIAQvwpW4hMepg6hlV7aAe0g2qz3ScP7FgAY+C8ZIvx2Ilr8kIOG5jATg6p1obhUbEHEJmtIEJg1Gf/OLl+8HA2nIIYUUrk4BrJMnsQ+Dmq5QVvwSlSl6fPSXaOlcM9G8qLIUbjf8Tf+M0lUHv1UrvitlRO6SwP7SFfvlvAjn+YMZa3OuiGDJz7NYexc2QPV7TNh/liT33zeXdl1R9tWSfEN8brkoe3QJMKDkFgKEk6Rnt/t8vLsOBiva1NNI9sjvfXxLuHDbxU3ZvSubsd4fqBb5Mu66W0sCdkDaKtjY98aW1n7IrPanunEg5a9r0+BdT62f3fjsl30bM8Xz41ck9T9TiLQWvRlbmRzdHJlYW0KZW5kb2JqCjcgMCBvYmoKPDwgL0ZpbHRlciAvRmxhdGVEZWNvZGUgL0xlbmd0aCAxMjggPj4Kc3RyZWFtCt/4XQqf1+o0KplAk4hjURefzhdY6zcQRqUcaIowVKMRev/9xFCscE+A2ObmsDTxw3mcfYv3IFQ3q0FNAv1P/v6910BNHwutQA6nFj7U/wfYycB4sOcv9OmYlVxJlIi6qKI4DGExc8mWC4Pt8b4k1r3PH0afAAln4HEhNXhSuE81ZW5kc3RyZWFtCmVuZG9iago4IDAgb2JqCjw8IC9DRiA8PCAvU3RkQ0YgPDwgL0F1dGhFdmVudCAvRG9jT3BlbiAvQ0ZNIC9BRVNWMiAvTGVuZ3RoIDE2ID4+ID4+IC9GaWx0ZXIgL1N0YW5kYXJkIC9MZW5ndGggMTI4IC9PIDw1NjZmYTg3M2VlMzNjNzk3Y2QzYjkwNGZkYWRmODE0YWZhMzRkZjlhMzhmNmVkNDFiOTg0ZTJjNmRhMmFhNmY1PiAvUCAtMTMyNCAvUiA0IC9TdG1GIC9TdGRDRiAvU3RyRiAvU3RkQ0YgL1UgPDk4YjgzMjkyZjYwZDY4YjcxNzJmZTY3N2Q0MmMxNDZjMDEyMjQ1NmE5MWJhZTUxMzQyNzNhNmRiMTM0Yzg3YzQ+IC9WIDQgPj4KZW5kb2JqCjkgMCBvYmoKPDwgL1R5cGUgL1hSZWYgL0xlbmd0aCA0NCAvRmlsdGVyIC9GbGF0ZURlY29kZSAvRGVjb2RlUGFybXMgPDwgL0NvbHVtbnMgNCAvUHJlZGljdG9yIDEyID4+IC9XIFsgMSAyIDEgXSAvSW5mbyA0IDAgUiAvUm9vdCAxIDAgUiAvU2l6ZSAxMCAvSUQgWzw0YzA1MTE4ZTNkNmI3OGU3ODA2NzBhNzZmODMyYmI3Mj48NGMwNTExOGUzZDZiNzhlNzgwNjcwYTc2ZjgzMmJiNzI+XSAvRW5jcnlwdCA4IDAgUiA+PgpzdHJlYW0KeJxjYmBgYGBiZOBnYGJgMASxDoFYDIxIxH8mob9MDAzHGZgYmPQYAERGBCMKZW5kc3RyZWFtCmVuZG9iagpzdGFydHhyZWYKMTAzMwolJUVPRgo='
const locked = () => new Blob([Uint8Array.from(atob(LOCKED), (c) => c.charCodeAt(0))])

it('an ordinary PDF loads as it is', async () => {
  const d = await PDFDocument.create()
  d.addPage([300, 200])
  expect((await loadPdf(new Blob([(await d.save()) as BlobPart]))).getPageCount()).toBe(1)
  expect(unlockPdf).not.toHaveBeenCalled()
})

it('a locked one is refused where it can’t be opened, so its pages are drawn instead', async () => {
  await expect(loadPdf(locked())).rejects.toBeInstanceOf(ProtectedPdf)
})

it('the iPad makes an open copy', async () => {
  ios.on = true
  const d = await loadPdf(locked())
  expect(d.isEncrypted).toBe(false)
  expect(d.getPageCount()).toBe(1)
  unlockPdf.mockRejectedValueOnce(new Error('no'))
  await expect(loadPdf(locked())).rejects.toBeInstanceOf(ProtectedPdf)
})
