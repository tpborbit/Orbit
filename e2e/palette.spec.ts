import { expect, test, type Page } from '@playwright/test'
import { freshApp } from './helpers'

async function newBoard(page: Page) {
  await freshApp(page, '/workspace')
  await page.getByRole('button', { name: 'New board' }).first().click()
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
  // New set lives in the More palettes drop-down (your top three show as rows)
  await page.getByTestId('more-palettes').click()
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
  // the toolbar stays still while dragging, even if something tries to scroll it
  const tools0 = await page.getByTestId('toolbar-tools').evaluate((e) => e.scrollLeft)
  const pal = await page.getByTestId('palette').evaluate((e) => [getComputedStyle(e).overflowX, e.scrollLeft] as const)
  expect(pal[0]).toBe('hidden')
  await page.getByTestId('toolbar-tools').evaluate((e) => (e.scrollLeft += 40))
  await page.getByTestId('palette').evaluate((e) => (e.scrollLeft += 40))
  await page.waitForTimeout(50)
  expect(await page.getByTestId('toolbar-tools').evaluate((e) => e.scrollLeft)).toBe(tools0)
  expect(await page.getByTestId('palette').evaluate((e) => e.scrollLeft)).toBe(pal[1])
  for (let x = a.x + a.width / 2; x <= b.x + b.width / 2; x += 8) await fire('pointermove', x, y)
  await fire('pointerup', b.x + b.width / 2, y)
  expect(await page.getByTestId('palette').evaluate((e) => getComputedStyle(e).overflowX)).toBe('auto') // unlocked again
  const after = await colours(page)
  expect(after).toEqual([before[1], before[2], before[3], before[0], ...before.slice(4)])
  // the drop doesn't count as a tap (no editor opened, colour not changed)
  await expect(page.getByText('Edit colour')).toHaveCount(0)
  // a quick tap still selects
  await sw.nth(2).click()
  await expect(sw.nth(2)).toHaveAttribute('aria-pressed', 'true')
  expect((await saved(page)).paletteSets.ink[0].colors).toEqual(after)
})

test('tapping the selected colour shows the full panel: edit, remove, palettes and presets', async ({ page }) => {
  await newBoard(page)
  const before = await colours(page)
  const sw = page.getByTestId('palette').getByTestId('palette-colour')
  await sw.nth(1).click() // select
  await sw.nth(1).click() // tap again → panel
  await expect(page.getByTestId('editing-colour')).toBeVisible()
  await expect(page.getByTestId('palette-set')).toHaveCount(1)
  await expect(page.getByTestId('preset-colour').first()).toBeVisible()
  await page.getByLabel('Hex colour').fill('#123456')
  // no Save: the bar colour changes as you pick
  await expect(page.getByTestId('colour-save')).toHaveCount(0)
  await expect.poll(() => colours(page)).toEqual([before[0], '#123456', ...before.slice(2)])
  // editing with a preset swatch changes the selected colour instead of adding one
  await sw.nth(1).click()
  await page.getByRole('button', { name: 'Change to #00c7be' }).click()
  expect(await colours(page)).toHaveLength(before.length) // changed in place, nothing added
  await expect(page.getByLabel('Hex colour')).toHaveValue(/00c7be/i)
  await expect.poll(() => colours(page)).toEqual([before[0], '#00c7be', ...before.slice(2)])
  await expect(sw.nth(1)).toHaveAttribute('aria-pressed', 'true')
  // remove from the same panel
  await sw.nth(1).click()
  await page.getByTestId('editing-colour').getByRole('button', { name: 'Remove' }).click()
  expect(await colours(page)).toEqual([before[0], ...before.slice(2)])
})

test('presets are yours to change: remove one, add your own, reset to Samut’s', async ({ page }) => {
  await newBoard(page)
  await page.getByTestId('add-colour').click()
  const n = await page.getByTestId('preset-colour').count()
  await page.getByTestId('presets-edit').click()
  await page.getByTestId('preset-remove').first().click()
  await expect(page.getByTestId('preset-remove')).toHaveCount(n - 1)
  await page.getByLabel('Hex colour').fill('#123456')
  await page.getByTestId('presets-add').click()
  await expect(page.getByTestId('preset-remove')).toHaveCount(n)
  await page.getByTestId('presets-edit').click()
  await expect(page.getByTestId('preset-colour').last()).toHaveAttribute('aria-label', /#123456/i)
  expect((await saved(page)).presetColors).toContain('#123456')
  await page.getByTestId('presets-edit').click()
  await page.getByTestId('presets-reset').click()
  await page.getByTestId('presets-edit').click()
  await expect(page.getByTestId('preset-colour')).toHaveCount(n)
  expect((await saved(page)).presetColors).toEqual([])
})

test('colour panel: + adds the picker colour to presets and your colours; Edit deletes', async ({ page }) => {
  await newBoard(page)
  await page.getByTestId('add-colour').click()
  await expect(page.getByTestId('palette-panel')).toBeVisible()
  const presetCount = await page.getByTestId('preset-colour').count()
  await page.getByLabel('Hex colour').fill('#3a7a5c')
  await page.getByTestId('presets-plus').click()
  await expect(page.getByTestId('preset-colour')).toHaveCount(presetCount + 1)
  await page.getByTestId('recent-plus').click()
  await expect(page.getByTestId('recent-colour')).toHaveCount(1)
  await page.getByTestId('recent-edit').click()
  await page.getByTestId('recent-remove').first().click()
  await expect(page.getByTestId('recent-remove')).toHaveCount(0)
  await page.getByTestId('presets-edit').click()
  await page.getByRole('button', { name: 'Remove #3a7a5c from presets' }).click()
  await page.getByTestId('presets-edit').click()
  await expect(page.getByTestId('preset-colour')).toHaveCount(presetCount)
})

test('palettes: top three as rows, the rest and ready-made ones in More palettes; choose your top three', async ({ page }) => {
  await newBoard(page)
  await page.getByTestId('add-colour').click()
  const rows = page.getByTestId('palettes').locator(':scope > [data-testid="palette-set"], :scope > [data-testid="ready-palette"]')
  await expect(rows).toHaveCount(3)
  await page.getByTestId('more-palettes').click()
  await expect(page.getByTestId('more-palettes-list').getByTestId('ready-palette').first()).toBeVisible()
  // pick Ocean as one of the top three
  await page.getByTestId('choose-top-three').click()
  await page.getByTestId('pin-palette').filter({ hasText: 'Ocean' }).click()
  await page.getByRole('button', { name: 'Done' }).click()
  await expect(rows.filter({ hasText: 'Ocean' })).toHaveCount(1)
  const s = await saved(page)
  expect(s.pinnedPalettes.ink).toContain('rm:Ocean')
  // using a ready-made palette makes it one of your sets (and it stays pinned)
  await rows.filter({ hasText: 'Ocean' }).click()
  const s2 = await saved(page)
  expect(s2.paletteSets.ink.map((x: { name: string }) => x.name)).toContain('Ocean')
  expect(s2.pinnedPalettes.ink.some((x: string) => x.startsWith('set:'))).toBe(true)
})
