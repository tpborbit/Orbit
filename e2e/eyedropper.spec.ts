import { expect, test, type Page } from '@playwright/test'
import { drawLocal, freshApp, installPointer, waitSaved } from './helpers'

const palette = (page: Page) => page.getByTestId('palette').getByTestId('palette-colour').evaluateAll((els) => els.map((e) => e.getAttribute('aria-label')!.replace('Colour ', '')))

async function boardWithShape(page: Page) {
  await freshApp(page, '/workspace')
  await page.getByRole('button', { name: 'New board' }).first().click()
  await expect(page.getByTestId('editor')).toHaveAttribute('data-ready', 'true')
  await installPointer(page)
  // a filled teal rectangle to pick from
  await page.evaluate(() => {
    const w = window as unknown as { __orbit: { store: { getState: () => { setToolOptions: (f: (x: Record<string, unknown>) => Record<string, unknown>) => void } } } }
    w.__orbit.store.getState().setToolOptions((x) => ({ ...x, shape: { ...(x.shape as object), kind: 'rect', stroke: '#00c7be', fill: '#00c7be' } }))
  })
  await page.keyboard.press('s')
  await drawLocal(page, 0, [-100, 0], [100, 150])
  await waitSaved(page)
  await page.keyboard.press('Escape')
  await page.keyboard.press('p')
}
/** screen point at the middle of the drawn rectangle */
const middle = (page: Page) =>
  page.evaluate(() => {
    const w = window as unknown as { __toClient: (s: number, x: number, y: number) => number[] }
    return w.__toClient(0, 0, 75)
  })

test('eye dropper: pick a colour from the page into the palette', async ({ page }) => {
  await boardWithShape(page)
  const before = await palette(page)
  await page.getByTestId('add-colour').click()
  await page.getByTestId('eyedropper-button').click()
  await expect(page.getByTestId('eyedropper')).toBeVisible()
  const [x, y] = await middle(page)
  await page.mouse.move(x - 40, y - 40)
  await page.mouse.down()
  await page.mouse.move(x, y, { steps: 5 })
  await expect(page.getByTestId('eyedropper-hex')).toHaveText('#00c7be')
  await page.mouse.up()
  await expect(page.getByTestId('eyedropper')).toHaveCount(0)
  expect(await palette(page)).toEqual([...before, '#00c7be'])
  await expect(page.getByRole('button', { name: 'Colour #00c7be', exact: true })).toHaveAttribute('aria-pressed', 'true')
})

test('eye dropper: replace the selected colour; Cancel leaves everything as it was', async ({ page }) => {
  await boardWithShape(page)
  const before = await palette(page)
  const sw = page.getByTestId('palette').getByTestId('palette-colour')
  await sw.nth(2).click()
  await sw.nth(2).click()
  await page.getByTestId('eyedropper-button').click()
  await page.getByTestId('eyedropper-cancel').click()
  await expect(page.getByTestId('eyedropper')).toHaveCount(0)
  expect(await palette(page)).toEqual(before)

  await sw.nth(2).click()
  await page.getByTestId('eyedropper-button').click()
  const [x, y] = await middle(page)
  await page.mouse.click(x, y)
  const after = await palette(page)
  expect(after).toHaveLength(before.length)
  expect(after[2]).toBe('#00c7be')
})
