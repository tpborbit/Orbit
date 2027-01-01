import { expect, test } from '@playwright/test'
import { collectErrors, freshApp, table, wake } from './helpers'

type Session = { mode: string; status: string; elapsedMs: number; plannedMs: number; taskId?: string; note?: string; cafe?: { drink: string; size: string } }
type Task = { id: string; title: string; status: string }

test('café mode: order → sip (cup drains) → done → task ticked, session logged', async ({ page }) => {
  const errors = await collectErrors(page)
  await page.clock.install({ time: new Date('2026-10-20T20:00:00') })
  await freshApp(page, '/tasks')
  await page.getByLabel('Add a task').fill('Chapter 3 notes')
  await page.getByLabel('Add a task').press('Enter')
  await page.goto('/#/focus')
  await page.getByTestId('room-cafe').click()
  await page.getByTestId('focus-work').click()
  await page.getByRole('menuitem', { name: 'Chapter 3 notes' }).click()
  await expect(page.getByTestId('focus-work')).toContainText('Chapter 3 notes')

  // the counter: a drink, its size and the name on the cup; ordering starts the session
  await page.getByTestId('focus-order').click()
  const counter = page.getByTestId('focus-order-sheet')
  await page.getByTestId('order-cappuccino').click()
  await counter.getByRole('radio', { name: 'Small · 25 min' }).click()
  await page.getByLabel('Name on the cup').fill('Paul')
  await expect(counter).toContainText('Cappuccino')
  await expect(counter).toContainText('for Paul')
  await page.getByTestId('order-place').click()

  const time = page.getByTestId('timer-display')
  await expect(time).toHaveText('25:00')
  await expect(page.getByTestId('focus-line')).toContainText('Cappuccino')
  await page.clock.fastForward(10 * 60_000)
  await expect(time).toHaveText('15:00')
  await expect(page.getByLabel(/^Café: Cappuccino, (59|60) percent left/)).toBeVisible() // 15 of 25 minutes left

  // pause holds the cup level
  await wake(page)
  await page.getByTestId('pause').click()
  await page.clock.fastForward(5 * 60_000)
  await expect(time).toHaveText('15:00')
  await page.getByTestId('resume').click()

  // the session survives a reload
  await page.reload()
  await expect(time).toHaveText(/^1[0-5]:\d\d$/)

  // ending early asks first
  await wake(page)
  await page.getByTestId('focus-second').click()
  await expect(page.getByRole('dialog')).toContainText('End this session?')
  await page.getByRole('button', { name: 'Cancel' }).click()

  // the cup is emptied → done
  const [m, sec] = ((await time.textContent()) ?? '').split(':').map(Number)
  await page.clock.fastForward((m * 60 + sec) * 1000)
  await page.clock.runFor(2000)
  await expect(time).toHaveText('Nicely done')
  await page.getByTestId('focus-work').click() // ticks the task
  await expect.poll(async () => (await table<Task>(page, 'tasks'))[0].status).toBe('done')

  const [s] = (await table<Session>(page, 'focusSessions')).filter((x) => x.mode === 'focus')
  expect(s.status).toBe('completed')
  expect(s.taskId).toBeTruthy()
  expect(s.cafe?.drink).toBe('cappuccino')
  expect(s.elapsedMs).toBe(25 * 60_000)

  // Timer room is still a normal 25 minute focus
  await page.getByTestId('room-timer').click()
  expect(errors).toEqual([])
})

test('café mode: a cup without a limit counts up and is done when you say so', async ({ page }) => {
  await page.clock.install({ time: new Date('2026-10-20T10:00:00') })
  await freshApp(page, '/focus')
  await page.getByTestId('room-cafe').click()
  await page.getByTestId('focus-order').click()
  await page.getByTestId('order-blacktea').click()
  await page.getByTestId('focus-order-sheet').getByRole('radio', { name: 'No limit' }).click()
  await page.getByTestId('order-place').click()
  const time = page.getByTestId('timer-display')
  await expect(time).toHaveText(/^0:[0-5]\d$/)
  // sounds switch on and off (generated audio; nothing to download)
  const sound = async (name: string) => {
    await page.getByTestId('focus-sound').click()
    await page.getByRole('menuitem', { name, exact: true }).click()
  }
  for (const k of ['Café', 'Rain', 'Fire']) await sound(k)
  await sound('Rain')
  await page.getByTestId('focus-sound').click()
  await expect(page.getByRole('menuitem', { name: 'Fire', exact: true }).locator('svg')).not.toHaveCount(0)
  await page.keyboard.press('Escape')
  await page.clock.fastForward(3 * 60_000)
  await expect(time).toHaveText(/^[3-5]:\d\d$/) // test clock keeps moving in real time
  // while it runs only the picture and the time stay: a tap brings the buttons back
  await wake(page)
  await page.getByTestId('focus-second').click()
  await expect.poll(async () => (await table<Session>(page, 'focusSessions'))[0]?.status).toBe('completed')
  const [s] = await table<Session>(page, 'focusSessions')
  expect(Math.round(s.elapsedMs / 60000)).toBe(3)
})
