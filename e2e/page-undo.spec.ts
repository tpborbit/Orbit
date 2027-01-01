import { expect, test } from '@playwright/test'
import { drawLocal, freshApp, installPointer, table, waitSaved } from './helpers'

type Doc = { pages: Array<{ id: string }> }
test('removing a page can be undone (toolbar Undo or the notification), ink and all', async ({ page }) => {
  await freshApp(page, '/documents')
  await page.getByRole('button', { name: 'New notebook' }).first().click()
  await page.getByRole('button', { name: 'Create' }).click()
  await expect(page.getByTestId('editor')).toHaveAttribute('data-ready', 'true')
  await installPointer(page)
  await drawLocal(page, 0, [100, 300], [300, 320]) // ink on page 1
  await waitSaved(page)
  const [d0] = await table<Doc>(page, 'documents')
  const ids0 = d0.pages.map((p) => p.id)
  if (!(await page.getByTestId('page-thumb').first().isVisible())) await page.getByRole('button', { name: 'Page thumbnails' }).click()
  // remove page 1
  await page.getByRole('button', { name: 'Page options' }).click()
  await page.getByRole('button', { name: 'Remove page' }).click()
  await page.getByRole('button', { name: 'Remove page', exact: true }).last().click()
  await expect.poll(async () => (await table<Doc>(page, 'documents'))[0].pages.length).toBe(ids0.length - 1)
  expect(await table(page, 'canvasObjects')).toHaveLength(0)
  // toolbar Undo brings it back in the same place, with its ink
  await page.getByTestId('main-toolbar').getByRole('button', { name: 'Undo' }).click()
  await expect.poll(async () => (await table<Doc>(page, 'documents'))[0].pages.map((p) => p.id)).toEqual(ids0)
  await expect.poll(async () => (await table(page, 'canvasObjects')).length).toBe(1)
  // redo removes it again; the notification's Undo also works
  await page.getByTestId('main-toolbar').getByRole('button', { name: 'Redo' }).click()
  await expect.poll(async () => (await table<Doc>(page, 'documents'))[0].pages.length).toBe(ids0.length - 1)
  await page.getByRole('button', { name: 'Page options' }).first().click()
  await page.getByRole('button', { name: 'Remove page' }).click()
  await page.getByRole('button', { name: 'Remove page', exact: true }).last().click()
  await expect.poll(async () => (await table<Doc>(page, 'documents'))[0].pages.length).toBe(ids0.length - 2)
  await page.locator('[aria-live] button', { hasText: 'Undo' }).last().click() // the notification's Undo
  await expect.poll(async () => (await table<Doc>(page, 'documents'))[0].pages.length).toBe(ids0.length - 1)
})
