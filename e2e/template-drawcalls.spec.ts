import { expect, test, type Page } from '@playwright/test'
import { freshApp } from './helpers'

async function notebook(page: Page, style: 'Dotted' | 'Grid' | 'Lined') {
  await freshApp(page, '/documents')
  await page.getByRole('button', { name: 'New notebook' }).first().click()
  await page.getByText(style, { exact: true }).click()
  await page.getByRole('button', { name: 'Create' }).click()
  await expect(page.getByTestId('editor')).toHaveAttribute('data-ready', 'true')
}
/** canvas fill()/stroke() calls during one full redraw of the editor */
const drawCalls = (page: Page) =>
  page.evaluate(() => {
    const P = CanvasRenderingContext2D.prototype
    const orig = { fill: P.fill, stroke: P.stroke }
    let n = 0
    P.fill = function (...a: unknown[]) {
      n++
      return (orig.fill as (...x: unknown[]) => void).apply(this, a)
    }
    P.stroke = function (...a: unknown[]) {
      n++
      return (orig.stroke as (...x: unknown[]) => void).apply(this, a)
    }
    try {
      ;(window as unknown as { __orbit: { editor: () => { stage: () => { getLayers: () => Array<{ draw: () => void }> } } } }).__orbit.editor().stage().getLayers().forEach((l) => l.draw())
    } finally {
      P.fill = orig.fill
      P.stroke = orig.stroke
    }
    return n
  })

for (const style of ['Dotted', 'Grid', 'Lined'] as const) {
  test(`${style} notebook pages redraw with a handful of draw calls (iPadOS 27 freeze)`, async ({ page }) => {
    await notebook(page, style)
    // was ~800 fills per visible dotted page; now one per page
    expect(await drawCalls(page)).toBeLessThan(60)
  })
}
