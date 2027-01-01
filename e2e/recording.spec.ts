import { expect, test, type Page } from '@playwright/test'
import { collectErrors, freshApp, installPointer, table, waitSaved } from './helpers'

type Obj = { id: string; ownerId: string; type: string; createdAt: string; data: Record<string, unknown> }
type Doc = { id: string; title: string; folderId?: string; favorite: boolean; pages: Array<{ id: string }> }
type Task = { id: string; title: string; links?: Array<{ documentId: string; pageId?: string }> }
type Rec = { id: string; ownerKey: string; startedAt: number; durationMs: number }

const toClient = (page: Page, x: number, y: number) =>
  page.evaluate(([x, y]) => (window as unknown as { __toClient: (a: number, b: number, c: number) => number[] }).__toClient(0, x, y), [x, y] as const)

async function pen(page: Page, pts: Array<[number, number]>, holdMs = 0, type = 'pen') {
  const c: number[][] = []
  for (const [x, y] of pts) c.push(await toClient(page, x, y))
  await page.evaluate(([c, type]) => {
    const els = document.querySelectorAll('[data-testid=canvas] canvas')
    const el = els[els.length - 1]
    ;(window as unknown as { __el: Element; __c: number[] }).__el = el
    ;(window as unknown as { __c: number[] }).__c = (c as number[][])[(c as number[][]).length - 1]
    ;(c as number[][]).forEach(([x, y], i) => el.dispatchEvent(new PointerEvent(i ? 'pointermove' : 'pointerdown', { bubbles: true, pointerId: 61, pointerType: type as string, clientX: x, clientY: y, pressure: 0.5, buttons: 1 })))
  }, [c, type] as const)
  if (holdMs) await page.waitForTimeout(holdMs)
  await page.evaluate((type) => {
    const w = window as unknown as { __el: Element; __c: number[] }
    w.__el.dispatchEvent(new PointerEvent('pointerup', { bubbles: true, pointerId: 61, pointerType: type, clientX: w.__c[0], clientY: w.__c[1] }))
  }, type)
}

async function newBoard(page: Page) {
  await freshApp(page, '/workspace')
  await page.getByRole('button', { name: 'New board' }).first().click()
  await expect(page.getByTestId('editor')).toHaveAttribute('data-ready', 'true')
  await installPointer(page)
}

async function importPlanner(page: Page) {
  await page.goto('/#/documents')
  await page.getByTestId('import-pdf').click()
  const fc = page.waitForEvent('filechooser')
  await page.getByTestId('choose-pdf').click()
  await (await fc).setFiles('e2e/fixtures/planner.pdf')
  await page.getByTestId('import-confirm').click()
  await expect(page.getByTestId('editor')).toHaveAttribute('data-ready', 'true')
  await installPointer(page)
}

test.use({
  launchOptions: { args: ['--use-fake-ui-for-media-stream', '--use-fake-device-for-media-stream'] },
  permissions: ['microphone'],
})

test('record while writing; playback fades ink written later; tapping ink jumps there', async ({ page }) => {
  const errors = await collectErrors(page)
  await newBoard(page)
  await pen(page, [[-300, 50], [-200, 60]]) // written before the recording
  await page.getByTestId('record-button').click()
  await page.getByTestId('record-start').click()
  await expect(page.getByTestId('record-stop')).toBeVisible()
  await page.waitForTimeout(700)
  await pen(page, [[-300, 150], [-200, 160]]) // early in the recording
  await page.waitForTimeout(1600)
  await pen(page, [[-300, 250], [-200, 260]]) // later in the recording
  await page.waitForTimeout(800)
  await page.getByTestId('record-stop').click()
  await expect(page.getByText(/Recording saved/)).toBeVisible()
  await waitSaved(page)
  const [rec] = await table<Rec>(page, 'recordings')
  expect(rec.durationMs).toBeGreaterThan(2500)
  expect((await table(page, 'files')).length).toBe(1)

  // open it: at 0:00 both recorded strokes are faded, the earlier ink is not
  await page.getByTestId('record-button').click()
  await page.getByTestId('recording-row').first().getByRole('button').first().click()
  await expect(page.getByTestId('playback-bar')).toBeVisible()
  const opacities = () =>
    page.evaluate(() => {
      const st = (window as unknown as { __orbit: { editor: () => { stage: () => { find: (s: string) => Array<{ opacity: () => number; y: () => number }> } } } }).__orbit.editor().stage()
      return st.find('.obj').map((n) => [Math.round(n.y()), n.opacity()])
    })
  await expect.poll(async () => (await opacities()).sort((a, b) => a[0] - b[0]).map((x) => x[1])).toEqual([1, 0.15, 0.15])

  // finger-tap the later stroke → audio jumps to (just before) when it was written
  const strokes = (await table<Obj>(page, 'canvasObjects')).sort((a, b) => a.createdAt.localeCompare(b.createdAt))
  const offset = Date.parse(strokes[2].createdAt) - rec.startedAt
  const [x, y] = await toClient(page, -250, 255)
  await page.evaluate(([x, y]) => {
    const els = document.querySelectorAll('[data-testid=canvas] canvas')
    const el = els[els.length - 1]
    el.dispatchEvent(new PointerEvent('pointerdown', { bubbles: true, pointerId: 71, pointerType: 'touch', clientX: x, clientY: y, buttons: 1 }))
    el.dispatchEvent(new PointerEvent('pointerup', { bubbles: true, pointerId: 71, pointerType: 'touch', clientX: x, clientY: y }))
  }, [x, y] as const)
  await page.waitForTimeout(400)
  await page.getByTestId('playback-toggle').click().catch(() => {}) // pause if it started
  const pos = await page.evaluate(() => Number((document.querySelector('[aria-label="Recording position"]') as HTMLInputElement).value))
  expect(Math.abs(pos - Math.max(0, offset - 1500))).toBeLessThan(900)
  expect(errors.filter((e) => !/play\(\)|NotAllowed|NotSupported|pause\(\)/.test(e))).toEqual([])
})
