import { expect, test, type Page } from '@playwright/test'
import { freshApp, table } from './helpers'

type Ev = { id: string; start: number; end: number }
type Task = { id: string; title: string; scheduledStart?: number; estimateMinutes?: number }

const at = (h: number, m = 0) => new Date(2026, 9, 21, h, m).getTime()

/** touch: press, optionally hold, move by dy pixels, release */
async function touchDrag(page: Page, x: number, y: number, dy: number, holdMs: number) {
  const el = page.getByTestId('schedule-block').first()
  await el.dispatchEvent('pointerdown', { pointerId: 5, pointerType: 'touch', clientX: x, clientY: y, button: 0, isPrimary: true })
  if (holdMs) await page.waitForTimeout(holdMs)
  for (let i = 1; i <= 8; i++) await el.dispatchEvent('pointermove', { pointerId: 5, pointerType: 'touch', clientX: x, clientY: y + (dy * i) / 8 })
  await el.dispatchEvent('pointerup', { pointerId: 5, pointerType: 'touch', clientX: x, clientY: y + dy })
}

test('planner: hold a box and drag to move it; hold an edge to resize; tap still opens', async ({ page }) => {
  await page.setViewportSize({ width: 1180, height: 1400 })
  await page.clock.install({ time: new Date(2026, 9, 21, 7, 0) })
  await freshApp(page, '/planner')
  await page.evaluate(
    ([s, e]) =>
      new Promise<void>((res) => {
        const r = indexedDB.open('orbit')
        r.onsuccess = () => {
          const tx = r.result.transaction('events', 'readwrite')
          tx.objectStore('events').put({ id: 'ev1', title: 'Biology lecture', start: s, end: e, allDay: false, color: '#0a84ff', notes: '', createdAt: '', updatedAt: '' })
          tx.oncomplete = () => (r.result.close(), res())
        }
      }),
    [at(9), at(10)] as const,
  )
  await page.reload()
  const block = page.getByTestId('schedule-block').first()
  await expect(block).toContainText('09:00–10:00')
  const b = (await block.boundingBox())!
  const HOUR = 60

  // quick swipe (no hold) does nothing
  await touchDrag(page, b.x + 40, b.y + b.height / 2, HOUR, 0)
  await page.waitForTimeout(400)
  expect((await table<Ev>(page, 'events'))[0].start).toBe(at(9))

  // hold + drag down 1.5 h → moves to 10:30–11:30 (15-min snap)
  await touchDrag(page, b.x + 40, b.y + b.height / 2, HOUR * 1.5, 450)
  await expect.poll(async () => (await table<Ev>(page, 'events'))[0].start).toBe(at(10, 30))
  expect((await table<Ev>(page, 'events'))[0].end).toBe(at(11, 30))
  await expect(block).toContainText('10:30–11:30')

  // hold the bottom edge + drag down 30 min → ends 12:00
  const b2 = (await block.boundingBox())!
  await touchDrag(page, b2.x + 40, b2.y + b2.height - 4, HOUR / 2, 450)
  await expect.poll(async () => (await table<Ev>(page, 'events'))[0].end).toBe(at(12))
  expect((await table<Ev>(page, 'events'))[0].start).toBe(at(10, 30))

  // hold the top edge + drag up 1 h → starts 09:30
  const b3 = (await block.boundingBox())!
  await touchDrag(page, b3.x + 40, b3.y + 4, -HOUR, 450)
  await expect.poll(async () => (await table<Ev>(page, 'events'))[0].start).toBe(at(9, 30))
  expect((await table<Ev>(page, 'events'))[0].end).toBe(at(12))

  // a plain tap still opens the event
  await block.click()
  await expect(page.getByRole('dialog')).toBeVisible()
})

test('planner: dragging a scheduled task block changes its start and length', async ({ page }) => {
  await page.setViewportSize({ width: 1180, height: 1400 })
  await page.clock.install({ time: new Date(2026, 9, 21, 7, 0) })
  await freshApp(page, '/planner')
  // tap the empty 09:00 hour (the grid starts at 06:00) and name the block (as on the iPad)
  await page.getByTestId('day-grid').click({ position: { x: 300, y: 3 * 60 + 15 } })
  await page.getByTestId('ask-field').fill('Revise chapter 2')
  await page.getByTestId('ask-ok').click()
  const block = page.getByTestId('schedule-block').first()
  await expect(block).toContainText('09:00–09:30')
  const b = (await block.boundingBox())!
  await touchDrag(page, b.x + 40, b.y + b.height - 4, 60 / 2, 450) // lengthen by 30 min
  await expect.poll(async () => (await table<Task>(page, 'tasks'))[0].estimateMinutes).toBe(60)
  expect((await table<Task>(page, 'tasks'))[0].scheduledStart).toBe(at(9))
})
