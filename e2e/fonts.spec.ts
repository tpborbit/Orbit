import { expect, test } from '@playwright/test'
import { freshApp } from './helpers'

const fam = (page: import('@playwright/test').Page, sel: string) => page.evaluate((s) => { const el = document.querySelector(s); return el ? getComputedStyle(el).fontFamily : '' }, sel)

test('heading font and text font are chosen separately, load, persist, and reset to the style', async ({ page }) => {
  await freshApp(page, '/settings')
  await expect(page.getByRole('radiogroup', { name: 'Heading font' }).getByRole('radio')).toHaveCount(13)
  await page.getByRole('radio', { name: 'Heading font: Kanit' }).click()
  await page.getByRole('radio', { name: 'Text font: Sarabun' }).click()
  await expect.poll(() => fam(page, 'h1')).toMatch(/^'?"?Kanit/)
  await expect.poll(() => fam(page, 'body')).toMatch(/^'?"?Sarabun/)
  // the font files really load (Thai + Latin)
  await expect.poll(() => page.evaluate(() => document.fonts.check('600 20px Kanit', 'ก') && document.fonts.check('400 16px Sarabun', 'ก'))).toBe(true)
  await page.waitForTimeout(800)
  await page.getByTestId('font-settings').screenshot({ path: 'test-results/fonts.png' })
  await page.reload()
  await expect.poll(() => fam(page, 'h1')).toMatch(/Kanit/)
  // style default again
  await page.getByRole('radio', { name: 'Heading font: Style default' }).click()
  await page.getByRole('radio', { name: 'Text font: Style default' }).click()
  await expect.poll(() => fam(page, 'body')).toMatch(/apple-system|system-ui/)
  // Paper style keeps its serif headings when the heading font is "Style default"
  await page.getByTestId('style-picker').getByRole('radio', { name: 'Paper' }).click()
  await expect.poll(() => fam(page, 'h1')).toMatch(/Iowan|Palatino/)
  await page.getByRole('radio', { name: 'Heading font: Mali' }).click()
  await expect.poll(() => fam(page, 'h1')).toMatch(/Mali/)
})
