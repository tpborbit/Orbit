import { expect, test } from '@playwright/test'
import { freshApp } from './helpers'

test('Back from a PDF returns to where it was opened (the folder), not the Planner', async ({ page }) => {
  await freshApp(page, '/documents')
  await page.getByTestId('new-folder').click()
  await page.getByLabel('Folder name').fill('Term 1')
  await page.getByLabel('Folder name').press('Enter')
  await page.getByRole('button', { name: 'Open folder Term 1' }).click()
  // imported as a planner (the default)
  await page.getByTestId('import-pdf').click()
  const fc = page.waitForEvent('filechooser')
  await page.getByTestId('choose-pdf').click()
  await (await fc).setFiles('e2e/fixtures/planner.pdf')
  await page.getByTestId('import-confirm').click()
  await expect(page.getByTestId('editor')).toHaveAttribute('data-ready', 'true')
  await page.getByRole('button', { name: 'Back', exact: true }).click()
  await expect(page).toHaveURL(/#\/documents\?folder=/)
  await expect(page.getByRole('navigation', { name: 'Folder path' })).toContainText('Term 1')

  // opened from the library again → back to the library
  await page.getByTestId('doc-card').click()
  await expect(page.getByTestId('editor')).toHaveAttribute('data-ready', 'true')
  await page.getByRole('button', { name: 'Back', exact: true }).click()
  await expect(page).toHaveURL(/#\/documents\?folder=/)

  // opened directly (e.g. after a reload) → its folder in the library
  await page.getByTestId('doc-card').click()
  await expect(page.getByTestId('editor')).toHaveAttribute('data-ready', 'true')
  await page.reload()
  await expect(page.getByTestId('editor')).toHaveAttribute('data-ready', 'true')
  await page.getByRole('button', { name: 'Back', exact: true }).click()
  await expect(page).toHaveURL(/#\/documents\?folder=/)
})
