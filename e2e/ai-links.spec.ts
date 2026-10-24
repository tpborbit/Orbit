import { expect, test } from '@playwright/test'
import { freshApp } from './helpers'

test('AI shortcuts in the side menu open ChatGPT / Gemini / Claude; editable in Settings', async ({ page, context }) => {
  await context.route(/chatgpt\.com|gemini\.google\.com|claude\.ai|perplexity\.ai/, (r) => r.fulfill({ status: 200, contentType: 'text/html', body: '<title>ai</title>ok' }))
  await freshApp(page, '/settings')
  const side = page.getByRole('complementary', { name: 'Primary' })
  const links = side.getByTestId('ai-link')
  await expect(links).toHaveCount(3)
  await expect(links.nth(0)).toHaveAccessibleName('Open ChatGPT')
  await expect(links.nth(1)).toHaveAccessibleName('Open Gemini')
  await expect(links.nth(2)).toHaveAccessibleName('Open Claude')
  // opens in a new browser tab/window (these sites can't be shown inside an app)
  const popup = page.waitForEvent('popup')
  await links.nth(2).click()
  expect((await popup).url()).toBe('https://claude.ai/new')
  // add one, move it to the top
  const box = page.getByTestId('ai-settings')
  await box.getByLabel('AI name').fill('Perplexity')
  await box.getByLabel('AI web address').fill('perplexity.ai')
  await box.getByRole('button', { name: 'Add' }).click()
  await expect(links).toHaveCount(4)
  for (let i = 0; i < 3; i++) await box.getByRole('button', { name: 'Move Perplexity up' }).click()
  await expect(links.nth(0)).toHaveAccessibleName('Open Perplexity')
  // collapsed side menu: still there as small badges
  await side.getByRole('button', { name: 'Collapse sidebar' }).click()
  await expect(links).toHaveCount(4)
  await side.getByRole('button', { name: 'Expand sidebar' }).click()
  // remove all → the AI section is hidden; reset brings the three back
  for (const n of ['Perplexity', 'ChatGPT', 'Gemini', 'Claude']) await box.getByRole('button', { name: `Remove ${n}` }).click()
  await expect(side.getByTestId('sidebar-ai')).toHaveCount(0)
  await box.getByRole('button', { name: /Reset to ChatGPT/ }).click()
  await expect(links).toHaveCount(3)
})
