import { expect, test } from '@playwright/test'
import { freshApp } from './helpers'

type W = { __orbit: { editor: () => { getViewport: () => { x: number; y: number; scale: number } } } }

test('Goodnotes-style transitions: cover zooms open, page glides, page shrinks back into its cover', async ({ page }) => {
  await freshApp(page, '/documents')
  await page.getByRole('button', { name: 'New notebook' }).first().click()
  await page.getByRole('button', { name: 'Create' }).click()
  await expect(page.getByTestId('editor')).toHaveAttribute('data-ready', 'true')
  // record the overlay's widest size on every frame (it only lives ~half a second)
  const watch = () =>
    page.evaluate(() => {
      const w = window as unknown as { __ovMax: number; __ovSeen: number }
      w.__ovMax = 0
      w.__ovSeen = 0
      const tick = () => {
        const o = document.querySelector('[data-testid="zoom-overlay"]')
        if (o) {
          w.__ovSeen++
          w.__ovMax = Math.max(w.__ovMax, o.getBoundingClientRect().width)
        }
        requestAnimationFrame(tick)
      }
      requestAnimationFrame(tick)
    })
  const seen = () => page.evaluate(() => (window as unknown as { __ovSeen: number }).__ovSeen)
  const widest = () => page.evaluate(() => (window as unknown as { __ovMax: number }).__ovMax)
  await watch()
  await page.getByRole('button', { name: 'Back' }).click()
  // close: an overlay shrinks into the cover, then goes away
  await expect.poll(seen).toBeGreaterThan(3)
  await expect(page.getByTestId('doc-card')).toBeVisible()
  await expect(page.getByTestId('zoom-overlay')).toHaveCount(0, { timeout: 3000 })

  // open: the cover grows (overlay bigger than the card), then the notebook shows
  const card = await page.getByTestId('doc-card').boundingBox()
  await watch()
  await page.getByTestId('doc-card').click()
  await expect.poll(widest).toBeGreaterThan(card!.width * 2)
  await expect(page.getByTestId('editor')).toHaveAttribute('data-ready', 'true')
  await expect(page.getByTestId('zoom-overlay')).toHaveCount(0, { timeout: 3000 })

  // next page glides (several in-between positions), it doesn't jump
  const ys: number[] = []
  await page.getByRole('button', { name: 'Next page' }).click()
  for (let i = 0; i < 12; i++) {
    ys.push(await page.evaluate(() => (window as unknown as W).__orbit.editor().getViewport().y))
    await page.waitForTimeout(30)
  }
  const distinct = new Set(ys.map((y) => Math.round(y))).size
  expect(distinct).toBeGreaterThan(3)
  await expect.poll(() => page.getByTestId('page-input').inputValue()).toBe('2')

  // menus spring out of their button
  await page.getByTestId('toolbar-settings-button').click()
  await expect(page.getByTestId('toolbar-settings').locator('xpath=ancestor::*[contains(@class,"anim-spring")]')).toHaveCount(1)
})

test('reduce motion: no zoom overlay, pages jump', async ({ page }) => {
  await page.emulateMedia({ reducedMotion: 'reduce' })
  await freshApp(page, '/documents')
  await page.getByRole('button', { name: 'New notebook' }).first().click()
  await page.getByRole('button', { name: 'Create' }).click()
  await expect(page.getByTestId('editor')).toHaveAttribute('data-ready', 'true')
  await page.getByRole('button', { name: 'Back' }).click()
  await expect(page.getByTestId('doc-card')).toBeVisible()
  await expect(page.getByTestId('zoom-overlay')).toHaveCount(0)
})
