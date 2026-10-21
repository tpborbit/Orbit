import { expect, test } from '@playwright/test'
import { collectErrors, freshApp, table } from './helpers'

type Session = { mode: string; status: string; elapsedMs: number; plannedMs: number; taskId?: string; note?: string; cafe?: { drink: string; size: string } }
type Task = { id: string; title: string; status: string }

test('café mode: order → sip (cup drains) → done → task ticked, session logged', async ({ page }) => {
  const errors = await collectErrors(page)
  await page.clock.install({ time: new Date('2026-10-20T20:00:00') })
  await freshApp(page, '/tasks')
  await page.getByLabel('Quick add task').fill('Chapter 3 notes')
  await page.getByLabel('Quick add task').press('Enter')
  await page.goto('/#/focus')
  await page.getByText('☕ Café').click()

  await page.getByTestId('cafe-enter').click()
  await expect(page.getByRole('button', { name: 'Choose a drink first' })).toBeDisabled()
  await page.getByTestId('drink-cappuccino').click()
  await page.getByRole('button', { name: 'Next', exact: true }).click()
  await page.getByTestId('size-tall').click()
  await page.getByRole('button', { name: 'Next', exact: true }).click()
  await expect(page.getByTestId('cafe-ticket')).toContainText('Tall Cappuccino')
  await expect(page.getByTestId('cafe-ticket')).toContainText('25 minutes')
  await page.getByLabel('Name on the cup').fill('Paul')
  await page.getByLabel('Link to a task').selectOption({ label: 'Chapter 3 notes' })
  await expect(page.getByTestId('cafe-intent')).toHaveValue('Chapter 3 notes') // filled from the task
  await page.getByTestId('cafe-start').click()

  const time = page.getByTestId('cafe-time')
  await expect(time).toHaveText('25:00')
  const fill = async () => Number(await page.getByTestId('cafe-cup').getAttribute('data-fill'))
  expect(await fill()).toBeCloseTo(1, 2)
  await page.clock.fastForward(10 * 60_000)
  await expect(time).toHaveText('15:00')
  expect(await fill()).toBeCloseTo(0.6, 2) // 15 of 25 minutes left

  // pause holds the cup level
  await page.getByTestId('cafe-pause').click()
  await page.clock.fastForward(5 * 60_000)
  await expect(time).toHaveText('15:00')
  await page.getByTestId('cafe-resume').click()

  // the session survives a reload
  await page.reload()
  await expect(page.getByTestId('cafe-time')).toHaveText(/^1[0-5]:\d\d$/)

  // finish early → counts as completed
  await page.getByTestId('cafe-finish').click()
  await expect(page.getByTestId('cafe-done')).toBeVisible()
  await expect(page.getByTestId('cafe-done')).toContainText('Good job, Paul!')
  await page.getByTestId('cafe-did-it').click()
  await expect(page.getByTestId('cafe-done')).toContainText('Task marked as done')

  const [s] = (await table<Session>(page, 'focusSessions')).filter((x) => x.mode === 'focus')
  expect(s.status).toBe('completed')
  expect(s.note).toBe('Chapter 3 notes')
  expect(s.cafe).toEqual({ drink: 'cappuccino', size: 'tall' })
  expect(s.elapsedMs).toBeGreaterThanOrEqual(10 * 60_000)
  expect(s.elapsedMs).toBeLessThan(16 * 60_000)
  expect((await table<Task>(page, 'tasks'))[0].status).toBe('done')

  // next cuppa → straight to the ticket with the same drink
  await page.getByTestId('cafe-next').click()
  await expect(page.getByTestId('cafe-ticket')).toContainText('Tall Cappuccino')
  await expect(page.getByTestId('session-row').first()).toContainText('☕')

  // Timer tab is back to the normal 25:00 focus
  await page.getByText('Timer', { exact: true }).click()
  await expect(page.getByTestId('timer-display')).toHaveText('25:00')
  expect(errors).toEqual([])
})

test('café mode: unlimited cup counts up and Stop asks first', async ({ page }) => {
  await page.clock.install({ time: new Date('2026-10-20T10:00:00') })
  await freshApp(page, '/focus')
  await page.getByText('☕ Café').click()
  await page.getByTestId('cafe-enter').click()
  await page.getByTestId('drink-blacktea').click()
  await page.getByRole('button', { name: 'Next', exact: true }).click()
  await page.getByTestId('size-unlimited').click()
  await page.getByRole('button', { name: 'Next', exact: true }).click()
  await page.getByTestId('cafe-intent').fill('read')
  await page.getByTestId('cafe-start').click()
  await expect(page.getByTestId('cafe-time')).toHaveText(/^00:[0-5]\d$/)
  // ambience layers switch on/off (generated audio; nothing to download)
  for (const k of ['cafe', 'rain', 'fire']) {
    await page.getByTestId(`amb-${k}`).click()
    await expect(page.getByTestId(`amb-${k}`)).toHaveAttribute('aria-pressed', 'true')
  }
  await page.getByTestId('amb-rain').click()
  await expect(page.getByTestId('amb-rain')).toHaveAttribute('aria-pressed', 'false')
  await page.clock.fastForward(3 * 60_000)
  await expect(page.getByTestId('cafe-time')).toHaveText(/^0[3-5]:\d\d$/) // test clock keeps moving in real time
  await page.getByRole('button', { name: 'Stop' }).click()
  await page.getByRole('button', { name: 'Leave', exact: true }).click()
  await expect(page.getByTestId('cafe-ticket')).toBeVisible()
  const [s] = await table<Session>(page, 'focusSessions')
  expect(s.status).toBe('interrupted')
  expect(Math.round(s.elapsedMs / 60000)).toBe(3)
})
