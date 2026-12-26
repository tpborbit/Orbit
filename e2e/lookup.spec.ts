import { expect, test, type Page } from '@playwright/test'
import { freshApp, installPointer } from './helpers'

async function holdWord(page: Page, x: number, y: number) {
  const [cx, cy] = await page.evaluate(([x, y]) => (window as unknown as { __toClient: (a: number, b: number, c: number) => number[] }).__toClient(0, x, y), [x, y] as const)
  await page.evaluate(([x, y]) => {
    const els = document.querySelectorAll('[data-testid=canvas] canvas')
    els[els.length - 1].dispatchEvent(new PointerEvent('pointerdown', { bubbles: true, pointerId: 3, pointerType: 'touch', clientX: x, clientY: y, buttons: 1 }))
  }, [cx, cy] as const)
  await page.waitForTimeout(700)
  await page.evaluate(([x, y]) => {
    const els = document.querySelectorAll('[data-testid=canvas] canvas')
    els[els.length - 1].dispatchEvent(new PointerEvent('pointerup', { bubbles: true, pointerId: 3, pointerType: 'touch', clientX: x, clientY: y }))
  }, [cx, cy] as const)
}

async function openPlanner(page: Page) {
  await freshApp(page, '/documents')
  await page.getByTestId('import-pdf').click()
  const fc = page.waitForEvent('filechooser')
  await page.getByTestId('choose-pdf').click()
  await (await fc).setFiles('e2e/fixtures/planner.pdf')
  await page.getByTestId('import-confirm').click()
  await expect(page.getByTestId('editor')).toHaveAttribute('data-ready', 'true')
  await installPointer(page)
}

test('PDF text: Look Up shows a definition, a Wikipedia summary, and search/translate links', async ({ page }) => {
  const asked: string[] = []
  // sample responses in the documented Wiktionary / Wikipedia formats
  await page.route(/wiktionary\.org\/api\/rest_v1\/page\/definition\//, (r) => {
    asked.push(r.request().headers()['api-user-agent'] ?? '')
    return r.fulfill({
      json: { en: [{ partOfSpeech: 'Noun', language: 'English', definitions: [{ definition: 'One who <a href="/wiki/plan">plans</a>.', parsedExamples: [{ example: 'She is a meticulous <b>planner</b>.' }] }, { definition: 'A diary or calendar for recording appointments.' }] }] },
    })
  })
  await page.route(/wikipedia\.org\/api\/rest_v1\/page\/summary\//, (r) =>
    r.fulfill({ json: { type: 'standard', title: 'Planner', extract: 'A planner is a book used to organise time and tasks.', content_urls: { mobile: { page: 'https://en.m.wikipedia.org/wiki/Planner' } } } }),
  )
  await openPlanner(page)
  // the page's text loads in the background: hold again until the word can be selected
  await expect(async () => {
    await holdWord(page, 85, 80) // "Planner"
    await expect(page.getByTestId('text-sel-menu')).toBeVisible({ timeout: 1500 })
  }).toPass({ timeout: 20_000 })
  await page.getByTestId('text-sel-menu').getByRole('menuitem', { name: 'Look Up' }).click()
  const box = page.getByTestId('lookup')
  await expect(box).toContainText('Planner')
  await expect(page.getByTestId('lookup-dictionary')).toContainText('One who plans.')
  await expect(page.getByTestId('lookup-dictionary')).toContainText('She is a meticulous planner.')
  await expect(page.getByTestId('lookup-wikipedia')).toContainText('organise time and tasks')
  await expect(box.getByRole('link', { name: 'Search the web' })).toHaveAttribute('href', /google\.com\/search\?q=Planner/)
  await expect(box.getByRole('link', { name: 'Translate to Thai' })).toHaveAttribute('href', /tl=th&text=Planner/)
  expect(asked[0]).toContain('Samut')
  await expect(page.getByTestId('text-sel-menu')).toHaveCount(0) // selection closed
})

test('Look Up with nothing found (or offline) still offers web search', async ({ page }) => {
  await page.route(/wiktionary\.org|wikipedia\.org/, (r) => r.fulfill({ status: 404, body: '' }))
  await openPlanner(page)
  await expect(async () => {
    await holdWord(page, 85, 80)
    await expect(page.getByTestId('text-sel-menu')).toBeVisible({ timeout: 1500 })
  }).toPass({ timeout: 20_000 })
  await page.getByTestId('text-sel-menu').getByRole('menuitem', { name: 'Look Up' }).click()
  await expect(page.getByTestId('lookup')).toContainText('No dictionary or encyclopedia entry found')
  await expect(page.getByTestId('lookup').getByRole('link', { name: 'Search the web' })).toBeVisible()
})
