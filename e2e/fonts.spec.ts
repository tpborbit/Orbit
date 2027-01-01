import { expect, test } from '@playwright/test'
import { freshApp } from './helpers'

/** the font rows are menus (as on the iPad): open one, pick a name */
async function pickFont(page: import('@playwright/test').Page, row: 'Heading font' | 'Text font', name: string) {
  await page.getByRole('button', { name: new RegExp(`^${row}: `) }).click()
  await page.getByRole('menuitem', { name, exact: true }).click()
}

const fam = (page: import('@playwright/test').Page, sel: string) => page.evaluate((s) => { const el = document.querySelector(s); return el ? getComputedStyle(el).fontFamily : '' }, sel)

test('heading font and text font are chosen separately, load, persist, and reset to the style', async ({ page }) => {
  await freshApp(page, '/settings')
  await page.getByRole('button', { name: /^Heading font: / }).click()
  await expect(page.getByRole('menuitem')).toHaveCount(13)
  await page.keyboard.press('Escape')
  await pickFont(page, 'Heading font', 'Kanit')
  await pickFont(page, 'Text font', 'Sarabun')
  await expect.poll(() => fam(page, 'h1')).toMatch(/^'?"?Kanit/)
  await expect.poll(() => fam(page, 'body')).toMatch(/^'?"?Sarabun/)
  // the font files really load for Thai (asked for: Settings shows no Thai sample now, so nothing else would)
  await expect.poll(() => page.evaluate(async () => (await document.fonts.load('600 20px Kanit', 'ก')).length > 0 && (await document.fonts.load('400 16px Sarabun', 'ก')).length > 0)).toBe(true)
  await page.waitForTimeout(800)
  await page.getByTestId('settings-page').screenshot({ path: 'test-results/fonts.png' })
  await page.reload()
  await expect.poll(() => fam(page, 'h1')).toMatch(/Kanit/)
  // style default again
  await pickFont(page, 'Heading font', 'Style default')
  await pickFont(page, 'Text font', 'Style default')
  await expect.poll(() => fam(page, 'body')).toMatch(/apple-system|system-ui/)
  // Paper style keeps its serif headings when the heading font is "Style default"
  await page.getByTestId('style-picker').getByRole('radio', { name: 'Paper' }).click()
  await expect.poll(() => fam(page, 'h1')).toMatch(/Iowan|Palatino/)
  await pickFont(page, 'Heading font', 'Mali')
  await expect.poll(() => fam(page, 'h1')).toMatch(/Mali/)
})
