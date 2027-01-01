import { expect, test, type Page } from '@playwright/test'
import { freshApp, table, waitSaved } from './helpers'

async function enablePets(page: Page) {
  await page.goto('/#/settings?section=appearance')
  await page.getByTestId('style-picker').getByRole('radio', { name: 'Cute' }).click()
  await page.getByTestId('settings-pets').click()
  for (const p of ['Ginger', 'Shiba', 'Goose']) await page.getByRole('button', { name: `${p} pet` }).click()
  await expect(page.getByTestId('pet-goose')).toBeVisible()
}
const petX = (page: Page, k: string) => page.getByTestId(`pet-${k}`).evaluate((e) => e.getBoundingClientRect().x)
const fire = (page: Page, type: string, x: number, y: number, pointerType: string) =>
  page.evaluate(
    ([type, x, y, pointerType]) => {
      const t = document.elementFromPoint(x as number, y as number) ?? document.body
      t.dispatchEvent(new PointerEvent(type as string, { bubbles: true, cancelable: true, pointerId: 31, pointerType: pointerType as string, clientX: x as number, clientY: y as number, pressure: 0.5, buttons: type === 'pointerup' ? 0 : 1, isPrimary: true }))
    },
    [type, x, y, pointerType] as const,
  )

test('pets: in every theme, they walk, react to a tap, and can be carried anywhere', async ({ page }) => {
  await freshApp(page, '/settings?section=pets')
  await expect(page.getByTestId('desk-pets')).toBeVisible() // Settings › Pets, whatever the theme
  await enablePets(page)
  // walking: someone moves within a few seconds
  const x0 = await Promise.all(['cat', 'dog', 'goose'].map((k) => petX(page, k)))
  await expect.poll(async () => (await Promise.all(['cat', 'dog', 'goose'].map((k) => petX(page, k)))).some((x, i) => Math.abs(x - x0[i]) > 4), { timeout: 8000 }).toBe(true)

  // tap → happy + speech bubble
  const dog = page.getByTestId('pet-dog')
  let b = (await dog.boundingBox())!
  await fire(page, 'pointerdown', b.x + 38, b.y + 30, 'touch')
  await fire(page, 'pointerup', b.x + 38, b.y + 30, 'touch')
  await expect(dog).toHaveAttribute('data-mode', 'happy')
  await expect(dog.getByTestId('pet-bubble')).toBeVisible()

  // carry the goose to the top of the screen: flustered while held, happy when dropped, stays there
  const goose = page.getByTestId('pet-goose')
  b = (await goose.boundingBox())!
  await fire(page, 'pointerdown', b.x + 38, b.y + 30, 'touch')
  for (let i = 1; i <= 8; i++) await fire(page, 'pointermove', b.x + 38 + i * 10, b.y + 30 - i * 60, 'touch')
  await expect(goose).toHaveAttribute('data-mode', 'held')
  await expect(goose.getByTestId('pet-bubble')).toBeVisible()
  await fire(page, 'pointerup', b.x + 118, b.y + 30 - 480, 'touch')
  await expect(goose).toHaveAttribute('data-mode', 'happy')
  await expect.poll(async () => (await goose.boundingBox())!.y).toBeLessThan(b.y - 400)
  const saved = await page.evaluate(() => JSON.parse(localStorage.getItem('orbit-pets') ?? '{}'))
  expect(saved.goose.bottom).toBeGreaterThan(400)
  // survives a reload at the new height
  await page.reload()
  await expect(goose).toBeVisible()
  expect((await goose.boundingBox())!.y).toBeLessThan(b.y - 400)

  // other themes keep the pets
  await page.goto('/#/settings?section=appearance')
  await page.getByTestId('style-picker').getByRole('radio', { name: 'Original' }).click()
  await expect(page.getByTestId('pet-cat')).toBeVisible()
  await page.getByTestId('style-picker').getByRole('radio', { name: 'Paper' }).click()
  await expect(page.getByTestId('pet-cat')).toBeVisible()
})

test('pets: the Pencil writes straight through a pet onto the page', async ({ page }) => {
  await freshApp(page, '/settings')
  await page.evaluate(() => localStorage.setItem('orbit-pets', JSON.stringify({ cat: { x: 560, bottom: 330 } })))
  await page.getByTestId('style-picker').getByRole('radio', { name: 'Cute' }).click()
  await page.getByTestId('settings-pets').click()
  await page.getByRole('button', { name: 'Ginger pet' }).click()
  await page.goto('/#/workspace')
  await page.getByRole('button', { name: 'New board' }).first().click()
  await expect(page.getByTestId('editor')).toHaveAttribute('data-ready', 'true')
  await page.keyboard.press('p')
  const cat = page.getByTestId('pet-cat')
  // keep it still for the test
  await page.evaluate(() => document.documentElement.classList.add('reduce-motion'))
  const b = (await cat.boundingBox())!
  const [x, y] = [b.x + 38, b.y + 30]
  expect(await page.evaluate(([x, y]) => !!document.elementFromPoint(x, y)?.closest('[data-testid=pet-cat]'), [x, y] as const)).toBe(true)
  await fire(page, 'pointerdown', x, y, 'pen')
  for (let i = 1; i <= 12; i++) await fire(page, 'pointermove', x + i * 8, y + i * 3, 'pen')
  await fire(page, 'pointerup', x + 96, y + 36, 'pen')
  await waitSaved(page)
  const strokes = (await table<{ type: string }>(page, 'canvasObjects')).filter((o) => o.type === 'stroke')
  expect(strokes).toHaveLength(1)
  await expect(cat).not.toHaveAttribute('data-mode', 'held') // the cat wasn't picked up
})
