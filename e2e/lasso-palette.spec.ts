import { expect, test } from '@playwright/test'
import { drawLocal, freshApp, installPointer, table, waitSaved } from './helpers'

type W = { __toClient: (a: number, b: number, c: number) => number[]; __ptr: (a: string, b: number, c: number[][]) => void }

test('lasso recolour uses my palette (including colours I added)', async ({ page }) => {
  await freshApp(page, '/workspace')
  await page.getByRole('button', { name: 'New board' }).first().click()
  await expect(page.getByTestId('editor')).toHaveAttribute('data-ready', 'true')
  await page.waitForTimeout(500)
  await installPointer(page)
  await page.keyboard.press('p')
  // add a colour to my palette, then go back to the default pen colour
  await page.getByTestId('add-colour').click()
  await page.getByRole('button', { name: 'Add colour #00c7be' }).click()
  await page.keyboard.press('Escape')
  const palette = await page
    .getByTestId('palette')
    .getByTestId('palette-colour')
    .evaluateAll((els) => els.map((e) => e.getAttribute('aria-label')!.replace('Colour ', '')))
  expect(palette).toContain('#00c7be')
  await page.getByTestId('palette').getByRole('button', { name: `Colour ${palette[0]}`, exact: true }).click()

  await drawLocal(page, 0, [-200, 100], [200, 100])
  await drawLocal(page, 0, [-200, 200], [200, 200])
  await waitSaved(page)

  await page.keyboard.press('l')
  const loop: number[][] = []
  for (let i = 0; i <= 40; i++) {
    const a = (i / 40) * Math.PI * 2
    loop.push(await page.evaluate(([px, py]) => (window as unknown as W).__toClient(0, px, py), [Math.cos(a) * 320, 150 + Math.sin(a) * 160] as const))
  }
  await page.evaluate((pts) => (window as unknown as W).__ptr('pen', 5, pts), loop)
  await expect(page.getByText('2 selected')).toBeVisible()

  const bar = page.getByTestId('style-bar')
  const offered = await bar.getByRole('button', { name: /^Colour #/ }).evaluateAll((els) => els.map((e) => e.getAttribute('aria-label')!.replace('Colour ', '')))
  expect(offered).toEqual(palette)
  await bar.getByRole('button', { name: 'Colour #00c7be', exact: true }).click()
  await waitSaved(page)
  const objs = await table<{ data: { color: string } }>(page, 'canvasObjects')
  expect(objs.map((o) => o.data.color)).toEqual(['#00c7be', '#00c7be'])
})
