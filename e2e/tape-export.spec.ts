import { expect, test, type Page } from '@playwright/test'
import { freshApp, table } from './helpers'

type Doc = { id: string; title: string; pages: Array<{ id: string }> }
type Exported = { name?: string; b64?: string; merge?: Array<unknown>; error?: string; files?: Array<{ name: string; b64: string }> }

async function open(page: Page) {
  await page.addInitScript(() => {
    const w = window as unknown as Record<string, unknown>
    w.__orbitNativeEditorMock = {
      open: () => (w.__nativeExtras = []),
      snapshots: (json: string) => (w.__nativeExtras as unknown[]).push(JSON.parse(json)),
    }
  })
  await freshApp(page, '/documents')
  await page.goto('/#/documents')
  await page.getByTestId('import-pdf').click()
  const fc = page.waitForEvent('filechooser')
  await page.getByTestId('choose-pdf').click()
  await (await fc).setFiles('e2e/fixtures/planner.pdf')
  await page.getByTestId('import-confirm').click()
  await expect(page.getByTestId('editor')).toHaveAttribute('data-ready', 'true')
  return (await table<Doc>(page, 'documents'))[0]
}

/** the darkest and lightest grey in part of a page's picture (page units, 595 wide) */
const greys = (page: Page, jpg: string, r: number[]) =>
  page.evaluate(
    async ([src, r]) => {
      const img = new Image()
      img.src = src as string
      await img.decode()
      const c = document.createElement('canvas')
      c.width = img.width
      c.height = img.height
      const g = c.getContext('2d')!
      g.drawImage(img, 0, 0)
      const [x, y, w, h, pw] = r as number[]
      const k = img.width / pw
      const d = g.getImageData(x * k, y * k, w * k, h * k).data
      let lo = 255
      let hi = 0
      for (let i = 0; i < d.length; i += 4) {
        const v = (d[i] + d[i + 1] + d[i + 2]) / 3
        lo = Math.min(lo, v)
        hi = Math.max(hi, v)
      }
      return [lo, hi]
    },
    [jpg, r] as const,
  )

test('export: tapes all covered, all removed; the notebook stays as it was', async ({ page }) => {
  const doc = await open(page)
  await page.evaluate(
    async ([docId, p1, p2]) => {
      const now = new Date().toISOString()
      const base = { rotation: 0, locked: false, createdAt: now, updatedAt: now }
      const text = (id: string, p: string) => ({ ...base, id, ownerId: `${docId}:${p}`, type: 'text', x: 100, y: 300, width: 300, height: 40, z: 5, data: { variant: 'text', text: 'SECRET ANSWER', fontSize: 28, color: '#000000', fill: '', align: 'left', bold: true } })
      const tape = (id: string, p: string, d: object) => ({ ...base, id, ownerId: `${docId}:${p}`, type: 'shape', x: 90, y: 290, width: 320, height: 60, z: 6, data: { stroke: '', fill: '', strokeWidth: 0, ...d } })
      const rows = [text('t1', p1), tape('w1', p1, { kind: 'washi', base: '#c8c8c8', opacity: 0.4, revealed: true, washi: {} }), text('t2', p2), tape('w2', p2, { kind: 'tape', fill: '#c8c8c8', revealed: false })]
      const req = indexedDB.open('orbit')
      await new Promise<void>((res, rej) => {
        req.onerror = () => rej(req.error)
        req.onsuccess = () => {
          const tx = req.result.transaction('canvasObjects', 'readwrite')
          rows.forEach((o) => tx.objectStore('canvasObjects').put(o))
          tx.oncomplete = () => res()
          tx.onerror = () => rej(tx.error)
        }
      })
      localStorage.setItem('orbit-native-editor', 'on')
    },
    [doc.id, doc.pages[0].id, doc.pages[1].id],
  )
  await page.goto('/#/documents')
  await page.getByRole('button', { name: `Open ${doc.title}` }).first().click()
  await expect.poll(() => page.evaluate(() => !!(window as unknown as { __orbitNativeEditorMock: { command?: unknown } }).__orbitNativeEditorMock.command)).toBe(true)
  const before = JSON.stringify(await table(page, 'canvasObjects'))
  let made = 0
  const run = async (o: Record<string, unknown>): Promise<Exported> => {
    const c = { cmd: 'export', pageIds: doc.pages.slice(0, 3).map((p) => p.id), format: 'pdf', mode: 'vector', annotations: true, background: true, ...o }
    await page.evaluate((j) => (window as unknown as { __orbitNativeEditorMock: { command: (j: string) => void } }).__orbitNativeEditorMock.command(j), JSON.stringify(c))
    made++
    const all = () => page.evaluate(() => ((window as unknown as { __nativeExtras: Array<{ exported?: unknown }> }).__nativeExtras ?? []).flatMap((e) => (e.exported ? [e.exported] : [])))
    await expect.poll(async () => (await all()).length, { timeout: 30000 }).toBe(made)
    return (await all())[made - 1] as Exported
  }

  // covered: the two pages with a tape are pictures (nothing of the PDF's own page behind them), the third keeps its page
  const practice = await run({ tapes: 'covered' })
  expect(practice.error).toBeUndefined()
  expect(practice.name).toContain('(practice)')
  expect(practice.merge!.map((m) => !!m)).toEqual([false, false, true])
  // seen in the pictures: one plain colour where the tapes are, the see-through and opened one too
  const pics = (await run({ tapes: 'covered', format: 'png' })).files!
  for (const f of pics.slice(0, 2)) {
    const [lo, hi] = await greys(page, `data:image/png;base64,${f.b64}`, [92, 292, 316, 56, 595])
    expect(lo).toBeGreaterThan(195)
    expect(hi).toBeLessThan(205)
  }
  // even without the writing
  const clean = (await run({ tapes: 'covered', format: 'png', annotations: false })).files!
  expect((await greys(page, `data:image/png;base64,${clean[0].b64}`, [92, 292, 316, 56, 595]))[0]).toBeGreaterThan(195)

  // removed: the answers show, no tape
  const answers = await run({ tapes: 'removed' })
  expect(answers.name).toContain('(answers)')
  expect(answers.merge!.every((m) => !!m)).toBe(true)
  const seen = (await run({ tapes: 'removed', format: 'png' })).files!
  for (const f of seen.slice(0, 2)) {
    const [lo, hi] = await greys(page, `data:image/png;base64,${f.b64}`, [92, 292, 316, 56, 595])
    expect(lo).toBeLessThan(60)
    expect(hi).toBeGreaterThan(250)
  }
  if (process.env.TAPE_OUT) {
    const fs = await import('node:fs')
    fs.writeFileSync(`${process.env.TAPE_OUT}/practice.pdf`, Buffer.from(practice.b64!, 'base64'))
    fs.writeFileSync(`${process.env.TAPE_OUT}/as.pdf`, Buffer.from((await run({ tapes: 'as' })).b64!, 'base64'))
    fs.writeFileSync(`${process.env.TAPE_OUT}/answers.pdf`, Buffer.from(answers.b64!, 'base64'))
    pics.forEach((f, i) => fs.writeFileSync(`${process.env.TAPE_OUT}/p${i}.png`, Buffer.from(f.b64, 'base64')))
  }
  expect(JSON.stringify(await table(page, 'canvasObjects'))).toBe(before)
})
