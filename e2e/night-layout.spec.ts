import { test, expect } from '@playwright/test'
import { freshApp } from './helpers'

test('page header actions sit at the right edge when no focus timer runs', async ({ page }) => {
  await freshApp(page, '/tasks')
  const header = page.getByTestId('page-header')
  await expect(header).toBeVisible()
  const pad = await header.evaluate((el) => parseFloat(getComputedStyle(el).paddingRight))
  expect(pad).toBe(0)
})

test('phone: the library shows two items per row', async ({ page }) => {
  await page.setViewportSize({ width: 390, height: 844 })
  await freshApp(page, '/documents')
  await page.waitForTimeout(800)
  await page.evaluate(async () => {
    const { db } = await import('/src/db/db.ts')
    const now = new Date().toISOString()
    for (const id of ['n1', 'n2'])
      await db.table('documents').put({ id, title: 'Notebook ' + id, kind: 'notebook', pages: [{ id: id + 'p', source: { kind: 'template', template: 'lined' }, width: 595, height: 842, rotation: 0 }], favorite: false, paper: 'white', isPlanner: false, createdAt: now, updatedAt: now })
  })
  const grid = page.getByTestId('doc-grid')
  await expect(grid).toBeVisible()
  const cols = await grid.evaluate((el) => getComputedStyle(el).gridTemplateColumns.split(' ').length)
  expect(cols).toBe(2)
})

test('phone: a project name has room next to its icon', async ({ page }) => {
  await page.setViewportSize({ width: 390, height: 844 })
  await freshApp(page, '/projects')
  await page.waitForTimeout(800)
  const id = await page.evaluate(async () => {
    const repo = await import('/src/db/repo.ts')
    return (await repo.createProject({ name: 'Pharmacology exam' })).id
  })
  await page.goto('/#/projects/' + id)
  const title = page.getByTestId('project-title')
  await expect(title).toBeVisible()
  expect((await title.boundingBox())!.width).toBeGreaterThan(190)
})

test('dark theme: board bars are nearly solid over the light canvas', async ({ page }) => {
  await freshApp(page, '/')
  await page.waitForTimeout(800)
  const id = await page.evaluate(async () => {
    const repo = await import('/src/db/repo.ts')
    await repo.updateSettings({ theme: 'dark', uiStyle: 'original' })
    return (await repo.createBoard({} as never)).id
  })
  await page.goto('/#/board/' + id)
  await expect(page.getByTestId('canvas')).toBeVisible()
  const fill = await page.evaluate(() => getComputedStyle(document.documentElement).getPropertyValue('--glass-fill').trim())
  expect(fill).toContain('0.93')
})

test('phone: the focus pill never covers a page header button', async ({ page }) => {
  await page.setViewportSize({ width: 390, height: 844 })
  await freshApp(page, '/focus')
  await page.getByRole('button', { name: /^start$/i }).first().click()
  await page.goto('/#/tasks')
  const pill = page.getByRole('button', { name: 'Open focus timer' })
  await expect(pill).toBeVisible()
  const btn = page.getByRole('button', { name: /new task/i }).first()
  const a = (await pill.boundingBox())!
  const b = (await btn.boundingBox())!
  const overlap = a.x < b.x + b.width && b.x < a.x + a.width && a.y < b.y + b.height && b.y < a.y + a.height
  expect(overlap).toBe(false)
})
