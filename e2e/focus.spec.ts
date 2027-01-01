import { expect, test } from '@playwright/test'
import { wake, freshApp, table, navItem } from './helpers'

type Session = { mode: string; status: string; elapsedMs: number; taskId?: string }

test('focus timer: start, pause, resume, navigate, reload, complete, history', async ({ page }) => {
  await page.clock.install({ time: new Date('2026-10-20T09:00:00') })
  await freshApp(page, '/tasks')
  // a task to link
  await page.getByLabel('Add a task').fill('Read chapter 4')
  await page.getByLabel('Add a task').press('Enter')
  await page.goto('/#/focus')
  await page.getByTestId('focus-work').click()
  await page.getByRole('menuitem', { name: 'Read chapter 4' }).click()
  const display = page.getByTestId('timer-display')
  await expect(display).toHaveText('25:00')

  // the installed clock runs in real time; stop it so slow page loads don't count
  await page.clock.pauseAt(new Date('2026-10-20T09:05:00'))
  await page.getByTestId('start').click()
  await page.clock.fastForward(60_000)
  await expect(display).toHaveText('24:00')

  await wake(page)
  await page.getByTestId('pause').click()
  await page.clock.fastForward(5 * 60_000) // paused time doesn't count
  await expect(display).toHaveText('24:00')
  await wake(page)
  await page.getByTestId('resume').click()
  await page.clock.fastForward(60_000)
  await expect(display).toHaveText('23:00')

  // Navigate away and back: session keeps running (full screen first goes back to the tabs, as on the iPad)
  await wake(page)
  await page.getByTestId('focus-leave').click()
  await navItem(page, 'Tasks').click()
  await page.clock.fastForward(60_000)
  await expect(page.getByRole('button', { name: 'Open focus timer' })).toContainText('22:00')
  await navItem(page, 'Focus').click()
  await expect(display).toHaveText('22:00')

  // Reload: remaining time is recalculated from timestamps (no double start, no false completion)
  await page.reload()
  await page.clock.resume() // the app starts up on timers: let it, then check
  await expect(display).toBeVisible()
  await page.clock.runFor(1000)
  await expect(display).toHaveText(/^2[01]:\d\d$|^22:00$/)
  expect(await table(page, 'focusSessions')).toHaveLength(0)

  // Complete: jump to the end (runFor fires every tick of 22 minutes, too slow on a busy machine), then let it settle
  await page.clock.fastForward(22 * 60_000)
  await page.clock.runFor(2000)
  // switched to the short break, which runs by itself (it started when focus ended)
  await expect(display).toHaveText('Nicely done')
  const line = page.getByTestId('focus-line')
  await expect(line).toContainText(/your break has started, [45]:\d\d/)
  const t0 = await line.textContent()
  await page.clock.runFor(3000)
  await expect(line).not.toHaveText(t0!)
  const sessions = await table<Session>(page, 'focusSessions')
  expect(sessions).toHaveLength(1)
  expect(sessions[0]).toMatchObject({ mode: 'focus', status: 'completed', elapsedMs: 25 * 60_000 })
  expect(sessions[0].taskId).toBeTruthy()
  const today = page.getByTestId('focus-today-line')
  await expect(today).toContainText(/25m today.*1 session/)
  await today.click()
  await expect(page.getByTestId('session-row')).toHaveCount(1)
})
