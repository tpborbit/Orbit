import { expect, test, type Page } from '@playwright/test'
import { collectErrors, freshApp, installPointer, table, waitSaved, navItem } from './helpers'

type Obj = { id: string; type: string; x: number; y: number; width: number; height: number; data: Record<string, unknown> }

const toClient = (page: Page, x: number, y: number) =>
  page.evaluate(([x, y]) => (window as unknown as { __toClient: (a: number, b: number, c: number) => number[] }).__toClient(0, x, y), [x, y] as const)

/** Pen stroke through surface-local points; optionally hold still at the end before lifting. */
async function penPath(page: Page, pts: Array<[number, number]>, holdMs = 0) {
  const client: number[][] = []
  for (const [x, y] of pts) client.push([...(await toClient(page, x, y)), 0.6])
  await page.evaluate((c) => {
    const els = document.querySelectorAll('[data-testid=canvas] canvas')
    const el = els[els.length - 1]
    const f = (n: string, [x, y, p]: number[]) => el.dispatchEvent(new PointerEvent(n, { bubbles: true, cancelable: true, pointerId: 9, pointerType: 'pen', clientX: x, clientY: y, pressure: p, buttons: n === 'pointerup' ? 0 : 1 }))
    f('pointerdown', c[0])
    for (const p of c.slice(1)) f('pointermove', p)
    ;(window as unknown as { __last: number[] }).__last = c[c.length - 1]
  }, client)
  if (holdMs) await page.waitForTimeout(holdMs)
  await page.evaluate(() => {
    const els = document.querySelectorAll('[data-testid=canvas] canvas')
    const el = els[els.length - 1]
    const [x, y] = (window as unknown as { __last: number[] }).__last
    el.dispatchEvent(new PointerEvent('pointerup', { bubbles: true, pointerId: 9, pointerType: 'pen', clientX: x, clientY: y, buttons: 0 }))
  })
}

const rectPath = (x: number, y: number, w: number, h: number): Array<[number, number]> => {
  const out: Array<[number, number]> = []
  const c: Array<[number, number]> = [[x, y], [x + w, y], [x + w, y + h], [x, y + h], [x, y]]
  for (let k = 0; k < 4; k++) for (let i = 0; i < 12; i++) out.push([c[k][0] + ((c[k + 1][0] - c[k][0]) * i) / 12 + Math.sin(i) * 1.2, c[k][1] + ((c[k + 1][1] - c[k][1]) * i) / 12 + Math.cos(i) * 1.2])
  out.push([x + 2, y + 1])
  return out
}

async function newBoard(page: Page) {
  await freshApp(page, '/workspace')
  await page.getByRole('button', { name: 'New board' }).first().click()
  await expect(page.getByTestId('editor')).toHaveAttribute('data-ready', 'true')
  await installPointer(page)
}

test('hold-to-shape: held rectangle becomes a clean shape; held line snaps to its corner; eraser removes shapes', async ({ page }) => {
  const errors = await collectErrors(page)
  await newBoard(page)
  await penPath(page, rectPath(-200, 60, 220, 140), 800)
  await waitSaved(page)
  let objs = await table<Obj>(page, 'canvasObjects')
  expect(objs).toHaveLength(1)
  expect(objs[0].type).toBe('shape')
  expect(objs[0].data.kind).toBe('rect')
  expect((objs[0].data as { radius?: number }).radius).toBe(6) // corners from the shape options

  // a held line ending near the rectangle's top-right corner connects to it
  const corner = { x: objs[0].x + objs[0].width, y: objs[0].y }
  const line: Array<[number, number]> = Array.from({ length: 20 }, (_, i) => [corner.x + 200 - i * 10.4, corner.y - 120 + i * 6.1])
  await penPath(page, line, 800)
  await waitSaved(page)
  objs = await table<Obj>(page, 'canvasObjects')
  const ln = objs.find((o) => o.data.kind === 'line')!
  const pts = ln.data.points as number[]
  const ends = [
    [ln.x + pts[0], ln.y + pts[1]],
    [ln.x + pts[2], ln.y + pts[3]],
  ]
  expect(ends.some(([x, y]) => Math.hypot(x - corner.x, y - corner.y) < 0.5)).toBe(true)

  // a quick stroke without holding stays ink
  await penPath(page, [[-200, 300], [-100, 330], [0, 300], [100, 340]])
  await waitSaved(page)
  expect((await table<Obj>(page, 'canvasObjects')).filter((o) => o.type === 'stroke')).toHaveLength(1)

  // eraser removes shapes
  await page.keyboard.press('e')
  await penPath(page, [[-200 + 110, 40], [-200 + 110, 90]])
  await waitSaved(page)
  expect((await table<Obj>(page, 'canvasObjects')).some((o) => o.data.kind === 'rect')).toBe(false)
  expect(errors).toEqual([])
})

test('select tool: Box/Lasso modes and drag anywhere inside a selection to move', async ({ page }) => {
  await newBoard(page)
  await penPath(page, [[-200, 100], [-100, 110], [0, 100]])
  await penPath(page, [[-200, 200], [-100, 210], [0, 200]])
  await waitSaved(page)
  const before = await table<Obj>(page, 'canvasObjects')

  await page.getByTestId('select-button').click() // box select
  await page.getByTestId('select-button').click() // open mode picker
  await page.getByRole('button', { name: /Lasso Circle items/ }).click()
  await expect(page.getByTestId('canvas')).toHaveAttribute('data-tool', 'lasso')
  const loop: Array<[number, number]> = Array.from({ length: 40 }, (_, i) => [-100 + Math.cos((i / 39) * Math.PI * 2) * 200, 150 + Math.sin((i / 39) * Math.PI * 2) * 110])
  await penPath(page, loop)
  await expect(page.getByText('2 selected')).toBeVisible()

  // drag from empty space between the two strokes (inside the selection box)
  await penPath(page, [[-100, 150], [-60, 170], [0, 190], [50, 200]])
  await waitSaved(page)
  const after = await table<Obj>(page, 'canvasObjects')
  for (const o of before) {
    const n = after.find((x) => x.id === o.id)!
    expect(n.x - o.x).toBeCloseTo(150, 0)
    expect(n.y - o.y).toBeCloseTo(50, 0)
  }
})

test('text: font and size from the toolbar', async ({ page }) => {
  await newBoard(page)
  await page.keyboard.press('t')
  await page.getByLabel('Font').first().selectOption('hand')
  await page.getByRole('button', { name: 'Larger text' }).click()
  await page.getByRole('button', { name: 'Larger text' }).click()
  await expect(page.getByTestId('text-size')).toHaveText('24')
  const [x, y] = await toClient(page, -100, 250)
  await page.mouse.click(x, y)
  await page.getByTestId('text-editor').fill('Hello')
  await page.keyboard.press('Escape')
  await waitSaved(page)
  const t = (await table<Obj>(page, 'canvasObjects')).find((o) => o.type === 'text')!
  expect(t.data.font).toBe('hand')
  expect(t.data.fontSize).toBe(24)
  // selected text is restyled from the inspector
  await page.keyboard.press('v')
  await page.mouse.click(x + 10, y + 5)
  await expect(page.getByText('1 selected')).toBeVisible()
  await page.getByRole('button', { name: 'Properties' }).click()
  await page.getByLabel('Font').last().selectOption('serif')
  await waitSaved(page)
  expect((await table<Obj>(page, 'canvasObjects')).find((o) => o.type === 'text')!.data.font).toBe('serif')
})

test('folders: create, move a document in, browse with breadcrumb', async ({ page }) => {
  await freshApp(page, '/documents')
  await page.getByRole('button', { name: 'New notebook' }).first().click()
  await page.getByPlaceholder('Title', { exact: true }).fill('Biology')
  await page.getByRole('button', { name: 'Create' }).click()
  await expect(page).toHaveURL(/#\/doc\//)
  await page.goto('/#/documents')
  await page.getByTestId('new-folder').click()
  await page.getByLabel('Folder name').fill('Semester 1')
  await page.getByLabel('Folder name').press('Enter')
  await expect(page.getByTestId('folder-card')).toHaveCount(1)
  await page.getByRole('button', { name: 'Biology options' }).click()
  await page.getByRole('menuitem', { name: 'Move to…' }).click()
  await page.getByTestId('folder-option').filter({ hasText: 'Semester 1' }).click()
  await expect(page.getByTestId('doc-card')).toHaveCount(0) // left the top level
  await page.getByRole('button', { name: 'Open folder Semester 1' }).click()
  await expect(page.getByTestId('doc-card')).toHaveCount(1)
  await expect(page.getByRole('navigation', { name: 'Folder path' })).toContainText('Semester 1')
  await page.getByRole('navigation', { name: 'Folder path' }).getByRole('button', { name: 'Notebooks' }).click()
  await expect(page.getByTestId('folder-card')).toContainText('1 notebook')
})

test('Study player can be dragged and stays where you put it', async ({ page }) => {
  await page.route(/youtube\.com|ytimg\.com|youtube-nocookie\.com/, (r) => r.abort())
  await freshApp(page, '/study')
  await page.getByRole('button', { name: 'Add a sample video' }).click()
  await page.getByRole('button', { name: /^Play / }).first().click()
  const h = page.getByTestId('dock-handle')
  await page.waitForTimeout(700) // (it pops up)
  const b = (await h.boundingBox())!
  await page.mouse.move(b.x + 12, b.y + b.height / 2)
  await page.mouse.down()
  await page.mouse.move(700, 150, { steps: 8 })
  await page.mouse.up()
  const p1 = (await page.getByLabel('Study With Me player').boundingBox())!
  expect(p1.y).toBeLessThan(200)
  expect(p1.x).toBeGreaterThan(500)
  await navItem(page, 'Tasks').click()
  const p2 = (await page.getByLabel('Study With Me player').boundingBox())!
  expect(Math.abs(p2.x - p1.x)).toBeLessThan(2)
  expect(Math.abs(p2.y - p1.y)).toBeLessThan(2)
})

test('Study player: previous / next video buttons', async ({ page }) => {
  await page.route(/youtube\.com|ytimg\.com|youtube-nocookie\.com|noembed/, (r) => r.abort())
  await freshApp(page, '/study')
  await page.getByRole('button', { name: 'Add a sample video' }).click()
  // (a video's queue is its group, as on the iPad: add the second one to the sample's group)
  await page.getByRole('button', { name: /^Lo-fi/ }).first().click()
  await page.getByRole('button', { name: 'Add video' }).first().click()
  await page.getByLabel('YouTube link').fill('https://www.youtube.com/watch?v=dQw4w9WgXcQ')
  await page.getByTestId('ask-ok').click()
  const cards = page.getByRole('button', { name: /^Play / })
  await expect(cards).toHaveCount(2)
  await cards.first().click()
  const player = page.getByLabel('Study With Me player')
  // previous and next go round the list
  await expect(player).toContainText(/\S/)
  const title = async () => (await player.innerText()).split('\n')[0] // (the lines under it come and go with YouTube)
  const first = await title()
  await player.getByRole('button', { name: 'Next video' }).click()
  await expect.poll(title).not.toBe(first)
  await player.getByRole('button', { name: 'Previous video' }).click()
  await expect.poll(title).toBe(first)
})
