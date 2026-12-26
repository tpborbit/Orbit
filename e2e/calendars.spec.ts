import { expect, test, type Page } from '@playwright/test'
import { freshApp, settled } from './helpers'

/* Device calendars (iPad / Android app), with a fake device calendar (window.__orbitCalendarMock). */

const day = (h: number, m = 0) => new Date(2026, 9, 21, h, m).getTime()

async function installCalendar(page: Page) {
  await page.addInitScript(
    ([meetS, meetE, standS, standE]) => {
      const w = window as unknown as Record<string, unknown>
      if (w.__orbitCalendarMock) return
      w.__orbitCalendarMock = {
        status: 'prompt',
        calendars: [
          { id: 'work', title: 'Work', color: '#FF9500', account: 'paul@company.com', writable: true },
          { id: 'hol', title: 'Thai holidays', color: '#34C759', account: 'paul@gmail.com', writable: false },
        ],
        events: [
          { id: 'm1', calendarId: 'work', title: 'Team meeting', start: meetS, end: meetE, allDay: false, notes: '', recurring: false, writable: true },
          { id: 's1', calendarId: 'work', title: 'Daily stand-up', start: standS, end: standE, allDay: false, notes: '', recurring: true, writable: true },
          { id: 'h1', calendarId: 'hol', title: 'Loy Krathong', start: 0, end: 0, startDay: '2026-10-21', endDay: '2026-10-22', allDay: true, notes: '', recurring: false, writable: false },
        ],
      }
    },
    [day(10), day(11), day(8, 30), day(8, 45)] as const,
  )
}
const mockEvents = (page: Page) => page.evaluate(() => (window as unknown as { __orbitCalendarMock: { events: { id: string; title: string; calendarId: string; start: number }[] } }).__orbitCalendarMock.events)

test('device calendars: connect, see events in the Planner, edit one, add one to a work calendar', async ({ page }) => {
  await page.setViewportSize({ width: 1180, height: 1400 })
  await page.clock.install({ time: new Date(2026, 9, 21, 7, 0) })
  await installCalendar(page)
  await freshApp(page, '/settings')

  // Settings shows one tidy row; tapping it opens the calendar sheet
  await expect(page.getByTestId('calendars-summary')).toHaveText('Not connected')
  await page.getByTestId('calendars-open').click()
  await settled(page)
  // Connect (asks the device) → calendars listed by account
  await page.getByTestId('calendars-connect-button').click()
  const list = page.getByTestId('calendars-list')
  // accounts start switched off and folded: only the emails are listed
  await expect(page.getByTestId('calendar-account')).toHaveCount(2)
  await expect(list).toContainText('paul@company.com')
  await page.getByRole('switch', { name: 'Show paul@company.com' }).click()
  await page.getByRole('switch', { name: 'Show paul@gmail.com' }).click()
  await expect(page.getByRole('switch', { name: 'Show Work' })).toHaveCount(0)
  // the arrow opens an account to choose its calendars, and folds it again
  await page.getByRole('button', { name: 'Show calendars of paul@gmail.com' }).click()
  await expect(list).toContainText('Thai holidays · read-only')
  await page.getByRole('button', { name: 'Hide calendars of paul@gmail.com' }).click()
  await expect(page.getByRole('switch', { name: 'Show Thai holidays' })).toHaveCount(0)
  await page.keyboard.press('Escape')
  await expect(page.getByTestId('calendars-summary')).toHaveText('2 accounts · 2 calendars in the Planner')

  // Planner (today): the calendar's events next to Orbit's
  await page.goto('/#/planner')
  await expect(page.getByTestId('schedule-block').filter({ hasText: 'Team meeting' })).toBeVisible()
  await expect(page.getByTestId('schedule-block').filter({ hasText: 'Daily stand-up' })).toBeVisible()
  await expect(page.getByTestId('planner-event').filter({ hasText: 'Loy Krathong' })).toBeVisible()

  // edit a calendar event → saved back to that calendar
  await page.getByTestId('schedule-block').filter({ hasText: 'Team meeting' }).click()
  await settled(page)
  await expect(page.getByTestId('event-calendar')).toContainText('Work')
  await page.getByLabel('Title').fill('Team meeting (room 4)')
  await page.getByRole('button', { name: 'Save' }).click()
  await expect(page.getByTestId('schedule-block').filter({ hasText: 'Team meeting (room 4)' })).toBeVisible()
  expect((await mockEvents(page)).find((e) => e.id === 'm1')?.title).toBe('Team meeting (room 4)')

  // a repeating event is shown but changed in the calendar app
  await page.getByTestId('schedule-block').filter({ hasText: 'Daily stand-up' }).click()
  await settled(page)
  await expect(page.getByTestId('event-calendar')).toContainText('Repeating events')
  await expect(page.getByRole('button', { name: 'Save' })).toHaveCount(0)
  await page.getByRole('button', { name: 'Close', exact: true }).last().click()

  // new event → choose the Work calendar (read-only calendars aren't offered)
  await page.getByRole('button', { name: 'Add event' }).click()
  await settled(page)
  const target = page.getByTestId('event-target')
  await expect(target.locator('option')).toHaveText(['Samut', 'Work · paul@company.com'])
  await target.selectOption('work')
  await page.getByLabel('Title').fill('Client call')
  await page.getByRole('button', { name: 'Save' }).click()
  await expect(page.getByTestId('schedule-block').filter({ hasText: 'Client call' })).toBeVisible()
  expect((await mockEvents(page)).find((e) => e.title === 'Client call')?.calendarId).toBe('work')

  // hide a calendar → its events leave the Planner
  await page.goto('/#/settings')
  await page.getByTestId('calendars-open').click()
  await settled(page)
  await page.getByRole('button', { name: 'Show calendars of paul@gmail.com' }).click()
  await page.getByRole('switch', { name: 'Show Thai holidays' }).click()
  await page.goto('/#/planner')
  await expect(page.getByTestId('schedule-block').filter({ hasText: 'Team meeting' })).toBeVisible()
  await expect(page.getByTestId('planner-event').filter({ hasText: 'Loy Krathong' })).toHaveCount(0)

  // switch an account off → all its calendars leave the Planner and its list folds away
  await page.goto('/#/settings')
  await page.getByTestId('calendars-open').click()
  await settled(page)
  await page.getByRole('switch', { name: 'Show paul@company.com' }).click()
  await page.goto('/#/planner')
  await expect(page.getByTestId('schedule-block').filter({ hasText: 'Team meeting' })).toHaveCount(0)
})

test('website: no device calendars, Settings explains where to connect them', async ({ page }) => {
  await freshApp(page, '/settings')
  await expect(page.getByTestId('calendars-web')).toContainText('Samut app')
})
