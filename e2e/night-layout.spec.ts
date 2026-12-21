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

test('planner day view: the first hour label is not clipped at the top', async ({ page }) => {
  await freshApp(page, '/planner')
  await page.waitForTimeout(600)
  const day = page.getByRole('button', { name: /^day$/i }).first()
  if (await day.isVisible().catch(() => false)) await day.click()
  const grid = page.getByTestId('day-grid')
  await expect(grid).toBeVisible()
  const label = grid.getByText('06:00', { exact: true }).first()
  await grid.evaluate((el) => { let p = el.parentElement; while (p && !/(auto|scroll)/.test(getComputedStyle(p).overflowY)) p = p.parentElement; if (p) p.scrollTop = 0 })
  const lb = (await label.boundingBox())!
  const scroller = await grid.evaluate((el) => {
    let p = el.parentElement
    while (p && !/(auto|scroll)/.test(getComputedStyle(p).overflowY)) p = p.parentElement
    const r = (p ?? document.body).getBoundingClientRect()
    return { top: r.top }
  })
  expect(lb.y).toBeGreaterThanOrEqual(scroller.top - 0.5)
})

test('phone: the focus timer fits the screen (Paper style, the widest)', async ({ page }) => {
  await page.setViewportSize({ width: 390, height: 844 })
  await freshApp(page, '/focus')
  await page.evaluate(async () => {
    const repo = await import('/src/db/repo.ts')
    await repo.updateSettings({ uiStyle: 'paper' } as never)
    // a long task name widened the "Working on" picker past the card
    await repo.createTask({ title: 'Study for สอบเภสัชวิทยา final exam: L15 Autonomic nervous system and receptors' } as never)
  })
  await page.waitForTimeout(500)
  const panel = page.getByTestId('focus-timer-panel')
  await expect(panel).toBeVisible()
  const b = (await panel.boundingBox())!
  expect(b.x + b.width).toBeLessThanOrEqual(390)
  const start = (await page.getByTestId('start').boundingBox())!
  expect(start.x + start.width).toBeLessThanOrEqual(390)
  // the "Working on" and "Project" pickers stay inside the card
  for (const sel of await panel.locator('select').all()) {
    const s = (await sel.boundingBox())!
    expect(s.x + s.width).toBeLessThanOrEqual(b.x + b.width)
  }
})

test('dialogs are solid: the page behind never shows through a form', async ({ page }) => {
  await freshApp(page, '/tasks')
  await page.evaluate(async () => {
    const repo = await import('/src/db/repo.ts')
    await repo.updateSettings({ theme: 'dark' } as never)
  })
  await page.getByRole('button', { name: 'New task', exact: true }).first().click()
  const dialog = page.getByRole('dialog')
  await expect(dialog).toBeVisible()
  const bg = await dialog.evaluate((el) => getComputedStyle(el).backgroundColor)
  // rgb(...) is opaque; rgba(..., a < 1) would let the page show through
  expect(bg.startsWith('rgb(') || /,\s*1\)$/.test(bg)).toBe(true)
})
