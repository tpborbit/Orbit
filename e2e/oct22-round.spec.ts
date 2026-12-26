import { expect, test, type Page } from '@playwright/test'
import { freshApp } from './helpers'

/** use the real first-run defaults (Cute mode + ginger cat) instead of the plain test look */
const realFirstRun = (page: Page) => page.addInitScript(() => ((window as unknown as Record<string, unknown>).__orbitFirstRunDefaults = null))

test('planner: the middle button names the day you are on and jumps back to today', async ({ page }) => {
  await freshApp(page, '/planner')
  const mid = page.getByTestId('planner-current')
  await expect(mid).toHaveText('Today')
  await page.getByRole('button', { name: 'Next' }).click()
  await expect(mid).toHaveText('Tomorrow')
  await page.getByRole('button', { name: 'Next' }).click()
  await expect(mid).not.toHaveText(/Today|Tomorrow|Yesterday/)
  await expect(mid).toHaveText(/^[A-Z][a-z]{2} \d{1,2} [A-Z][a-z]{2}$/) // e.g. "Sat 24 Oct"
  await mid.click()
  await expect(mid).toHaveText('Today')
  await page.getByRole('button', { name: 'Previous' }).click()
  await expect(mid).toHaveText('Yesterday')
  // week + month views
  await mid.click()
  await page.getByRole('radio', { name: 'Week' }).click()
  await expect(mid).toHaveText('This week')
  await page.getByRole('button', { name: 'Next' }).click()
  await expect(mid).toHaveText('Next week')
  await page.getByRole('radio', { name: 'Month' }).click()
  await expect(mid).not.toHaveText('This month')
  await mid.click()
  await expect(mid).toHaveText('This month')
})

test('sidebar menu: Notebooks is second by default; order can be changed in Settings and reset', async ({ page }) => {
  await page.setViewportSize({ width: 1180, height: 820 })
  await freshApp(page, '/settings')
  const side = page.getByRole('complementary', { name: 'Primary' })
  const labels = () => side.getByRole('link').evaluateAll((els) => els.map((e) => (e.getAttribute('title') ?? e.textContent ?? '').trim()))
  await expect.poll(async () => (await labels()).slice(0, 2).join('|')).toMatch(/Home.*\|.*Notebooks/)
  // move Planner to the top
  const box = page.getByTestId('nav-customizer')
  for (let i = 3; i > 0; i--) {
    await box.getByRole('button', { name: 'Move Planner up' }).click()
    await expect(box.getByTestId('nav-order-row').nth(i - 1)).toContainText('Planner')
  }
  await expect(box.getByRole('button', { name: 'Move Planner up' })).toBeDisabled()
  await expect.poll(async () => (await labels())[0]).toContain('Planner')
  await box.getByRole('button', { name: 'Reset to default' }).click()
  await expect.poll(async () => (await labels())[0]).toContain('Home')
})

test('first time in Samut: the Paper look, Cute mode off', async ({ page }) => {
  await realFirstRun(page)
  await freshApp(page, '/')
  await expect(page.locator('html')).toHaveClass(/\bui-paper\b/)
  await expect(page.locator('html')).not.toHaveClass(/\bcute\b/)
})

test('pets congratulate when focus ends and encourage when the break ends', async ({ page }) => {
  await page.clock.install({ time: new Date('2026-10-20T09:00:00') })
  await page.addInitScript(() => ((window as unknown as Record<string, unknown>).__orbitFirstRunDefaults = { cute: true, pets: ['cat'] }))
  await freshApp(page, '/focus')
  const cat = page.getByTestId('pet-cat')
  await expect(cat).toBeVisible()
  await page.getByTestId('start').click()
  await page.clock.fastForward(25 * 60_000)
  await page.clock.runFor(2000)
  await expect(page.getByTestId('timer-display')).toHaveText(/^0[45]:\d\d$/) // on the break now
  await expect(cat).toHaveAttribute('data-mode', 'proud')
  await expect(cat.getByTestId('pet-bubble')).toHaveText(/focus|did it|proud/i)
  await expect(cat.getByTestId('pet-confetti')).toBeVisible()
  // break: start it (if not auto-started) and let it run out
  if (await page.getByTestId('start').isVisible()) await page.getByTestId('start').click()
  await page.clock.fastForward(5 * 60_000)
  await page.clock.runFor(2000)
  await expect(cat).toHaveAttribute('data-mode', 'cheer')
  await expect(cat.getByTestId('pet-bubble')).toHaveText(/got this|focus|round/i)
})
