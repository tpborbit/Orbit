import { expect, test, type Page } from '@playwright/test'
import { freshApp, table } from './helpers'

/** a small PNG made in the browser */
async function png(page: Page, color = '#ff66aa') {
  const b64 = await page.evaluate((color) => {
    const c = document.createElement('canvas')
    c.width = c.height = 64
    const x = c.getContext('2d')!
    x.fillStyle = color
    x.beginPath()
    x.arc(32, 32, 30, 0, Math.PI * 2)
    x.fill()
    return c.toDataURL('image/png').split(',')[1]
  }, color)
  return { name: 'me.png', mimeType: 'image/png', buffer: Buffer.from(b64, 'base64') }
}

test('sidebar and toolbar icons: built-in icon, imported image, reset', async ({ page }) => {
  await freshApp(page, '/settings')
  // sidebar: Tasks → built-in study icon
  await page.getByRole('button', { name: 'Change icon for Tasks' }).click()
  await expect(page.getByTestId('icon-picker')).toBeVisible()
  await page.getByTestId('builtin-icon').first().click()
  const nav = page.getByRole('link', { name: 'Tasks' }).first()
  await expect(nav.locator('img')).toHaveCount(1)
  // toolbar: Pen → my own picture
  await page.getByRole('button', { name: 'Change icon for Pen (fountain / ballpoint / brush)', exact: true }).click()
  const fc = page.waitForEvent('filechooser')
  await page.getByTestId('icon-import').click()
  await (await fc).setFiles(await png(page))
  await expect.poll(async () => ((await table<{ customIcons?: Record<string, { kind: string }> }>(page, 'settings'))[0].customIcons?.['tool:pen']?.kind)).toBe('image')
  // used in the editor toolbar
  await page.goto('/#/workspace')
  await page.getByRole('button', { name: 'New board' }).click()
  await expect(page.getByTestId('editor')).toHaveAttribute('data-ready', 'true')
  await expect(page.getByTestId('toolbar-tools').getByRole('button', { name: /^Pen/ }).first().locator('img')).toHaveCount(1)
  // reset
  await page.goto('/#/settings')
  await page.getByRole('button', { name: 'Change icon for Tasks' }).click()
  await page.getByTestId('icon-reset').click()
  await expect(nav.locator('img')).toHaveCount(0)
  await expect(nav.locator('svg.lucide')).toHaveCount(1)
})

test('folder icon and document cover (emoji and picture)', async ({ page }) => {
  await freshApp(page, '/documents')
  await page.getByRole('button', { name: 'New notebook' }).click()
  await page.getByPlaceholder('e.g. Physics notes').fill('Maths')
  await page.getByRole('button', { name: 'Create' }).click()
  await expect(page).toHaveURL(/#\/doc\//)
  await page.goBack()
  await page.getByTestId('new-folder').click()
  await page.getByLabel('Folder name').fill('Fun')
  await page.getByTestId('create-folder').click()
  // folder → emoji
  await page.getByRole('button', { name: 'Folder options' }).click()
  await page.getByRole('button', { name: 'Change icon…' }).click()
  await page.getByRole('button', { name: 'Emoji', exact: true }).click()
  await page.getByTestId('builtin-icon').nth(3).click()
  await expect(page.getByTestId('folder-icon')).toBeVisible()
  // document → my picture as cover
  await page.getByRole('button', { name: 'Document options' }).click()
  await page.getByRole('button', { name: 'Set cover…' }).click()
  const fc = page.waitForEvent('filechooser')
  await page.getByTestId('icon-import').click()
  await (await fc).setFiles(await png(page, '#33aaff'))
  await expect(page.getByTestId('doc-cover').locator('img')).toHaveCount(1)
  const [doc] = await table<{ cover?: { kind: string } }>(page, 'documents')
  expect(doc.cover?.kind).toBe('image')
  // back to the first page
  await page.getByRole('button', { name: 'Document options' }).click()
  await page.getByRole('button', { name: 'Change cover…' }).click()
  await page.getByTestId('icon-reset').click()
  await expect(page.getByTestId('doc-cover')).toHaveCount(0)
})
