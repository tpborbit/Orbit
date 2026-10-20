import { expect, test, type Page } from '@playwright/test'
import { freshApp, installPointer, drawLocal, table, waitSaved } from './helpers'

type Doc = { pages: Array<{ id: string; source: { index?: number } }> }
type Obj = { ownerId: string; type: string }

async function importPlanner(page: Page) {
  await freshApp(page, '/documents')
  await page.getByTestId('import-pdf').click()
  const fc = page.waitForEvent('filechooser')
  await page.getByTestId('choose-pdf').click()
  await (await fc).setFiles('e2e/fixtures/planner.pdf')
  await page.getByTestId('import-confirm').click()
  await expect(page.getByTestId('editor')).toHaveAttribute('data-ready', 'true')
}
const order = async (page: Page) => (await table<Doc>(page, 'documents'))[0].pages.map((p) => p.source.index)

test('page sidebar: one ••• menu per page (never overlaps), hold-and-drag reorders, ink follows its page', async ({ page }) => {
  await page.setViewportSize({ width: 1180, height: 820 })
  await importPlanner(page)
  await installPointer(page)
  await drawLocal(page, 0, [100, 300], [300, 320]) // ink on page 1
  await waitSaved(page)

  // the menu button sits inside the thumbnail, and its actions work
  const first = page.getByTestId('page-thumb').first()
  const tb = (await first.boundingBox())!
  const mb = (await page.getByRole('button', { name: 'Page options' }).boundingBox())!
  expect(mb.y + mb.height).toBeLessThan(tb.y + tb.height)
  await page.getByRole('button', { name: 'Page options' }).click()
  await page.getByRole('button', { name: 'Move down' }).click()
  await expect.poll(() => order(page)).toEqual([1, 0, 2, 3, 4])

  // hold page 1 (now first thumbnail = original page 2) and drag it below the 3rd thumbnail
  const thumbs = page.getByTestId('page-thumb')
  const a = (await thumbs.nth(0).boundingBox())!
  const c = (await thumbs.nth(2).boundingBox())!
  await page.mouse.move(a.x + a.width / 2, a.y + a.height / 2)
  await page.mouse.down()
  await page.waitForTimeout(500) // hold
  await page.mouse.move(a.x + a.width / 2, c.y + c.height * 0.8, { steps: 10 })
  await expect(page.getByTestId('drop-indicator')).toBeVisible()
  await page.mouse.up()
  await expect.poll(() => order(page)).toEqual([0, 2, 1, 3, 4])

  // a quick drag (no hold) does not reorder
  const b0 = (await thumbs.nth(0).boundingBox())!
  await page.mouse.move(b0.x + b0.width / 2, b0.y + 20)
  await page.mouse.down()
  await page.mouse.move(b0.x + b0.width / 2, b0.y + 300, { steps: 4 })
  await page.mouse.up()
  await page.waitForTimeout(300)
  expect(await order(page)).toEqual([0, 2, 1, 3, 4])

  // the ink is still on original page 1
  const d = (await table<Doc>(page, 'documents'))[0]
  const p1 = d.pages.find((p) => p.source.index === 0)!
  expect((await table<Obj>(page, 'canvasObjects')).filter((o) => o.type === 'stroke').map((o) => o.ownerId.split(':')[1])).toEqual([p1.id])
})

test('minimised Study player has a working Play / Pause button', async ({ page }) => {
  // stand-in for the YouTube IFrame API (the real one needs the internet)
  await page.addInitScript(() => {
    type Ev = { onReady?: () => void; onStateChange?: (e: { data: number }) => void }
    class FakePlayer {
      ev: Ev
      constructor(_el: HTMLElement, o: { events: Ev }) {
        this.ev = o.events
        setTimeout(() => this.ev.onReady?.(), 10)
      }
      playVideo() {
        ;(window as unknown as { __yt: string }).__yt = 'playing'
        this.ev.onStateChange?.({ data: 1 })
      }
      pauseVideo() {
        ;(window as unknown as { __yt: string }).__yt = 'paused'
        this.ev.onStateChange?.({ data: 2 })
      }
      destroy() {}
    }
    ;(window as unknown as { YT: unknown }).YT = { Player: FakePlayer }
  })
  await freshApp(page, '/study')
  await page.getByRole('button', { name: 'Add a sample video' }).click()
  await page.getByRole('button', { name: /^Play / }).first().click()
  await page.getByRole('button', { name: 'Collapse player' }).click()
  const btn = page.getByTestId('dock-play')
  await expect(btn).toHaveAttribute('aria-label', 'Play video')
  await btn.click()
  await expect(btn).toHaveAttribute('aria-label', 'Pause video')
  expect(await page.evaluate(() => (window as unknown as { __yt: string }).__yt)).toBe('playing')
  await btn.click()
  await expect(btn).toHaveAttribute('aria-label', 'Play video')
  expect(await page.evaluate(() => (window as unknown as { __yt: string }).__yt)).toBe('paused')
  await expect(page.getByRole('button', { name: 'Expand player' })).toBeVisible() // stayed minimised
})
