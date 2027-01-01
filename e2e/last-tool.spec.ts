import { expect, test } from '@playwright/test'
import { freshApp } from './helpers'

test('notes open with the tool you used last (not always the fountain pen)', async ({ page }) => {
  await freshApp(page, '/documents')
  await page.getByRole('button', { name: 'New notebook' }).first().click()
  await page.getByRole('button', { name: 'Create' }).click()
  await expect(page.getByTestId('editor')).toHaveAttribute('data-ready', 'true')
  await expect(page.getByTestId('canvas')).toHaveAttribute('data-tool', 'fountain') // first time: the pen
  await page.keyboard.press('b') // pencil
  await expect(page.getByTestId('canvas')).toHaveAttribute('data-tool', 'pencil')
  // leave, open another notebook → still the pencil
  await page.goto('/#/documents')
  await page.getByRole('button', { name: 'New notebook' }).first().click()
  await page.getByRole('button', { name: 'Create' }).click()
  await expect(page.getByTestId('editor')).toHaveAttribute('data-ready', 'true')
  await expect(page.getByTestId('canvas')).toHaveAttribute('data-tool', 'pencil')
  // and after a reload
  await page.keyboard.press('n') // ballpoint
  await page.reload()
  await expect(page.getByTestId('editor')).toHaveAttribute('data-ready', 'true')
  await expect(page.getByTestId('canvas')).toHaveAttribute('data-tool', 'ballpoint')
})
