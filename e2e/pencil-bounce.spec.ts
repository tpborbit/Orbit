import { expect, test } from '@playwright/test'
import { freshApp, installPointer, table, waitSaved } from './helpers'

type W = { __toClient: (s: number, x: number, y: number) => number[]; __ptr: (t: string, id: number, pts: number[][]) => void }
const client = (page: import('@playwright/test').Page, w: number[][]) => page.evaluate((w) => w.map(([x, y, p]) => [...(window as unknown as W).__toClient(0, x, y).slice(0, 2), p]), w)

test('Pencil bounce right after lifting is ignored; a real dot a moment later is kept', async ({ page }) => {
  await freshApp(page, '/workspace')
  await page.getByRole('button', { name: 'New board' }).first().click()
  await expect(page.getByTestId('editor')).toHaveAttribute('data-ready', 'true')
  await installPointer(page)
  await page.keyboard.press('p')
  const line: number[][] = []
  for (let i = 0; i <= 30; i++) line.push([-150 + i * 5, 0, 0.6])
  const stroke = await client(page, line)
  const blip = await client(page, [[0, 1, 0.2], [1, 1, 0.15]]) // touches down again right at the end
  await page.evaluate(([a, b]) => {
    const w = window as unknown as W
    w.__ptr('pen', 3, a)
    w.__ptr('pen', 4, b) // same instant: the tip sprang back
  }, [stroke, blip] as const)
  await waitSaved(page)
  expect(await table(page, 'canvasObjects')).toHaveLength(1)
  // a deliberate dot (a period) after a short pause is written
  await page.waitForTimeout(250)
  await page.evaluate((b) => (window as unknown as W).__ptr('pen', 5, b), blip)
  await waitSaved(page)
  expect(await table(page, 'canvasObjects')).toHaveLength(2)
})

test('open notebooks stay in the sidebar, also when it is collapsed', async ({ page }) => {
  await freshApp(page, '/documents')
  await page.getByRole('button', { name: 'New notebook' }).first().click()
  await page.getByRole('button', { name: 'Create' }).click()
  await expect(page.getByTestId('editor')).toHaveAttribute('data-ready', 'true')
  await page.goto('/#/')
  const side = page.getByRole('complementary', { name: 'Primary' })
  await expect(side.getByTestId('open-doc')).toHaveCount(1)
  await side.getByRole('button', { name: 'Collapse sidebar' }).click()
  await expect(side.getByTestId('open-doc')).toHaveCount(1)
  await side.getByTestId('open-doc').click()
  await expect(page.getByTestId('editor')).toHaveAttribute('data-ready', 'true')
})
