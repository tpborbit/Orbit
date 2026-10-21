import { expect, test, type Page } from '@playwright/test'
import { freshApp } from './helpers'

async function newBoard(page: Page) {
  await freshApp(page, '/workspace')
  await page.getByRole('button', { name: 'New board' }).click()
  await expect(page.getByTestId('editor')).toHaveAttribute('data-ready', 'true')
  await page.keyboard.press('p')
}
const colours = (page: Page) => page.getByTestId('palette').getByTestId('palette-colour').evaluateAll((els) => els.map((e) => e.getAttribute('aria-label')!.replace('Colour ', '')))
const saved = (page: Page) => page.evaluate(() => JSON.parse(localStorage.getItem('orbit-tool-options') ?? '{}'))

test('colour panel: presets and custom colours, no limit; custom colours are remembered', async ({ page }) => {
  await newBoard(page)
  const start = await colours(page)
  await page.getByTestId('add-colour').click()
  await expect(page.getByTestId('palette-panel')).toBeVisible()
  // add 14 presets (more than the old 16-colour cap overall)
  const presets = page.getByTestId('preset-colour')
  const already = new Set(start)
  let added = 0
  for (let i = 0; added < 14; i++) {
    const label = (await presets.nth(i).getAttribute('aria-label'))!
    if (label.startsWith('Add')) added++
    await presets.nth(i).click()
  }
  expect((await colours(page)).length).toBe(start.length + 14)
  expect((await colours(page)).length).toBeGreaterThan(16)
  // tapping a preset already in the palette just selects it (no duplicate)
  await presets.first().click()
  expect((await colours(page)).length).toBe(start.length + 14)
  void already
  // custom colour
  await page.getByLabel('Hex colour').fill('#f4a3c0')
  await page.getByTestId('colour-save').click()
  await expect(page.getByRole('button', { name: 'Colour #f4a3c0', exact: true })).toHaveAttribute('aria-pressed', 'true')
  await expect(page.getByTestId('recent-colour')).toHaveCount(1)
  expect((await saved(page)).recentColors).toEqual(['#f4a3c0'])
})

test('palette sets: make a new set, switch between sets, rename and delete', async ({ page }) => {
  await newBoard(page)
  const original = await colours(page)
  await page.getByTestId('add-colour').click()
  await page.getByTestId('new-palette-set').click()
  await page.getByLabel('Palette set name').fill('Exam')
  await page.getByRole('button', { name: 'Done' }).click()
  // edit the new set: add a colour
  await page.getByRole('button', { name: 'Add colour #00c7be' }).click()
  expect(await colours(page)).toEqual([...original, '#00c7be'])
  // back to the first set: its colours are unchanged
  await page.getByRole('button', { name: 'Use palette set My palette' }).click()
  expect(await colours(page)).toEqual(original)
  await page.getByRole('button', { name: 'Use palette set Exam' }).click()
  expect(await colours(page)).toEqual([...original, '#00c7be'])
  // persisted
  const s = await saved(page)
  expect(s.paletteSets.ink.map((x: { name: string }) => x.name)).toEqual(['My palette', 'Exam'])
  // delete the active set → falls back to the other
  await page.getByRole('button', { name: 'Delete Exam' }).click()
  await page.getByRole('button', { name: 'Delete', exact: true }).click()
  await expect(page.getByTestId('palette-set')).toHaveCount(1)
  expect(await colours(page)).toEqual(original)
})

test('hold a palette colour and drag it to a new place', async ({ page }) => {
  await newBoard(page)
  const before = await colours(page)
  const sw = page.getByTestId('palette').getByTestId('palette-colour')
  const a = (await sw.nth(0).boundingBox())!
  const b = (await sw.nth(3).boundingBox())!
  const fire = (type: string, x: number, y: number) =>
    page.evaluate(
      ([type, x, y]) => {
        const target = document.elementFromPoint(x as number, y as number) ?? document.body
        target.dispatchEvent(new PointerEvent(type as string, { bubbles: true, pointerId: 7, pointerType: 'touch', clientX: x as number, clientY: y as number, buttons: type === 'pointerup' ? 0 : 1, isPrimary: true }))
      },
      [type, x, y] as const,
    )
  const y = a.y + a.height / 2
  await fire('pointerdown', a.x + a.width / 2, y)
  await page.waitForTimeout(500) // hold
  for (let x = a.x + a.width / 2; x <= b.x + b.width / 2; x += 8) await fire('pointermove', x, y)
  await fire('pointerup', b.x + b.width / 2, y)
  const after = await colours(page)
  expect(after).toEqual([before[1], before[2], before[3], before[0], ...before.slice(4)])
  // the drop doesn't count as a tap (no editor opened, colour not changed)
  await expect(page.getByText('Edit colour')).toHaveCount(0)
  // a quick tap still selects
  await sw.nth(2).click()
  await expect(sw.nth(2)).toHaveAttribute('aria-pressed', 'true')
  expect((await saved(page)).paletteSets.ink[0].colors).toEqual(after)
})
