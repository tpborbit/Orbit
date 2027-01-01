import { expect, test, type Page } from '@playwright/test'
import { freshApp, table, navItem } from './helpers'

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
  await freshApp(page, '/settings?section=icons')
  // sidebar: Tasks → built-in study icon
  await page.getByRole('button', { name: 'Change icon for Tasks' }).click()
  await expect(page.getByTestId('icon-picker')).toBeVisible()
  await page.getByTestId('builtin-icon').first().click()
  const nav = navItem(page, 'Tasks')
  await expect(nav.locator('img')).toHaveCount(1)
  // toolbar: Pen → my own picture
  await page.getByRole('button', { name: 'Change icon for Pen (fountain / ballpoint / brush)', exact: true }).click()
  const fc = page.waitForEvent('filechooser')
  await page.getByTestId('icon-import').click()
  await (await fc).setFiles(await png(page))
  // crop step: keep the default (rounded) and use it
  await expect(page.getByTestId('icon-cropper')).toBeVisible()
  await page.getByTestId('icon-crop-done').click()
  await expect.poll(async () => ((await table<{ customIcons?: Record<string, { kind: string }> }>(page, 'settings'))[0].customIcons?.['tool:pen']?.kind)).toBe('image')
  // used in the editor toolbar
  await page.goto('/#/workspace')
  await page.getByRole('button', { name: 'New board' }).first().click()
  await expect(page.getByTestId('editor')).toHaveAttribute('data-ready', 'true')
  await expect(page.getByTestId('toolbar-tools').getByRole('button', { name: /^Pen/ }).first().locator('img')).toHaveCount(1)
  // reset
  await page.goto('/#/settings?section=icons')
  await page.getByRole('button', { name: 'Change icon for Tasks' }).click()
  await page.getByTestId('icon-reset').click()
  await expect(nav.locator('img')).toHaveCount(0)
  await expect(nav.locator('svg.lucide')).toHaveCount(1)
})

test('folder icon and document cover (emoji and picture)', async ({ page }) => {
  await freshApp(page, '/documents')
  await page.getByRole('button', { name: 'New notebook' }).first().click()
  await page.getByPlaceholder('Title', { exact: true }).fill('Maths')
  await page.getByRole('button', { name: 'Create' }).click()
  await expect(page).toHaveURL(/#\/doc\//)
  await page.goBack()
  await page.getByTestId('new-folder').click()
  await page.getByLabel('Folder name').fill('Fun')
  await page.getByLabel('Folder name').press('Enter')
  // folder → emoji
  await page.getByRole('button', { name: 'Fun options' }).click()
  await page.getByRole('menuitem', { name: 'Icon…' }).click()
  await page.getByRole('button', { name: 'Emoji', exact: true }).click()
  await page.getByTestId('builtin-icon').nth(3).click()
  await expect(page.getByTestId('folder-icon')).toBeVisible()
  // document → my picture as cover
  await page.getByRole('button', { name: 'Maths options' }).click()
  await page.getByRole('menuitem', { name: 'More' }).click()
  await page.getByRole('menuitem', { name: 'Set cover…' }).click()
  const fc = page.waitForEvent('filechooser')
  await page.getByTestId('icon-import').click()
  await (await fc).setFiles(await png(page, '#33aaff'))
  await expect(page.getByTestId('doc-card').getByTestId('doc-cover').locator('img')).toHaveCount(1) // (the Continue strip shows it too)
  const [doc] = await table<{ cover?: { kind: string } }>(page, 'documents')
  expect(doc.cover?.kind).toBe('image')
  // back to the first page
  await page.getByRole('button', { name: 'Maths options' }).click()
  await page.getByRole('menuitem', { name: 'More' }).click()
  await page.getByRole('menuitem', { name: 'Change cover…' }).click()
  await page.getByTestId('icon-reset').click()
  await expect(page.getByTestId('doc-cover')).toHaveCount(0)
})

test('imported icon: crop it to a heart (or circle, star…) before using it', async ({ page }) => {
  await freshApp(page, '/settings?section=icons')
  await page.getByRole('button', { name: 'Change icon for Planner' }).click()
  const fc = page.waitForEvent('filechooser')
  await page.getByTestId('icon-import').click()
  // a wide photo: 200×100, left half green, right half purple
  const b64 = await page.evaluate(() => {
    const c = document.createElement('canvas')
    c.width = 200
    c.height = 100
    const x = c.getContext('2d')!
    x.fillStyle = '#22aa44'
    x.fillRect(0, 0, 100, 100)
    x.fillStyle = '#8844cc'
    x.fillRect(100, 0, 100, 100)
    return c.toDataURL('image/png').split(',')[1]
  })
  await (await fc).setFiles({ name: 'wide.png', mimeType: 'image/png', buffer: Buffer.from(b64, 'base64') })
  await expect(page.getByTestId('icon-cropper')).toBeVisible()
  for (const name of ['Square', 'Rounded', 'Circle', 'Heart', 'Star', 'Flower', 'Hexagon', 'Triangle']) await expect(page.getByRole('radio', { name, exact: true })).toBeVisible()
  await page.getByRole('radio', { name: 'Heart' }).click()
  // the square frame starts centred; move it fully onto the green half
  const fr = (await page.getByTestId('icon-crop-frame').boundingBox())!
  expect(Math.abs(fr.width - fr.height)).toBeLessThan(1.5)
  await page.mouse.move(fr.x + fr.width / 2, fr.y + fr.height / 2)
  await page.mouse.down()
  await page.mouse.move(fr.x - 200, fr.y + fr.height / 2, { steps: 5 })
  await page.mouse.up()
  if (process.env.SHOTS) await page.getByRole('dialog').screenshot({ path: `${process.env.SHOTS}/icon-crop-heart.png` })
  await page.getByTestId('icon-crop-done').click()
  await expect(page.getByTestId('icon-cropper')).toHaveCount(0)
  const choice = await expect
    .poll(async () => ((await table<{ customIcons?: Record<string, { kind: string; shape?: string; fileId?: string }> }>(page, 'settings'))[0].customIcons?.['nav:/planner']?.shape))
    .toBe('heart')
  void choice
  // the stored icon: a 256 px PNG — green inside the heart, transparent in the corners
  const px = await page.evaluate(async () => {
    const s = await new Promise<{ customIcons: Record<string, { fileId: string }> }>((res) => {
      const r = indexedDB.open('orbit')
      r.onsuccess = () => {
        const q = r.result.transaction('settings').objectStore('settings').get('settings')
        q.onsuccess = () => res(q.result)
      }
    })
    const file = await new Promise<{ blob: Blob }>((res) => {
      const r = indexedDB.open('orbit')
      r.onsuccess = () => {
        const q = r.result.transaction('files').objectStore('files').get(s.customIcons['nav:/planner'].fileId)
        q.onsuccess = () => res(q.result)
      }
    })
    const bmp = await createImageBitmap(file.blob)
    const c = document.createElement('canvas')
    c.width = bmp.width
    c.height = bmp.height
    const g = c.getContext('2d')!
    g.drawImage(bmp, 0, 0)
    const at = (x: number, y: number) => Array.from(g.getImageData(x, y, 1, 1).data)
    return { w: bmp.width, centre: at(128, 140), corner: at(4, 4), bottomCorner: at(250, 250) }
  })
  expect(px.w).toBe(256)
  expect(px.centre[1]).toBeGreaterThan(140) // green
  expect(px.centre[3]).toBe(255)
  expect(px.corner[3]).toBe(0) // outside the heart: see-through
  expect(px.bottomCorner[3]).toBe(0)
  // shown in the sidebar
  await expect(navItem(page, 'Planner').locator('img')).toHaveCount(1)
})
