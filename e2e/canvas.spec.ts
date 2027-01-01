import { expect, test } from '@playwright/test'
import { collectErrors, drawLocal, freshApp, installPointer, table, waitSaved } from './helpers'

type Obj = { id: string; type: string; x: number; y: number; width: number; height: number; data: Record<string, unknown> }

test('infinite canvas: create, draw, text, shape, move, zoom, undo/redo, persist', async ({ page }) => {
  const errors = await collectErrors(page)
  await freshApp(page, '/workspace')
  await page.getByRole('button', { name: 'New board' }).first().click()
  await expect(page.getByTestId('editor')).toHaveAttribute('data-ready', 'true')
  await expect(page.locator('[data-testid=canvas] canvas').first()).toBeVisible()
  await page.waitForTimeout(400)
  await installPointer(page)

  // Pen with pressure
  await drawLocal(page, 0, [-200, 0], [200, 20])
  // Finger in default "Pencil writes, finger navigates" mode must NOT draw
  await drawLocal(page, 0, [-200, 100], [0, 150], 'touch')
  await waitSaved(page)
  let objs = await table<Obj>(page, 'canvasObjects')
  expect(objs.filter((o) => o.type === 'stroke')).toHaveLength(1)
  expect(objs[0].data.pressure).toBe(true)

  // Text
  await page.keyboard.press('t')
  await expect(page.getByTestId('canvas')).toHaveAttribute('data-tool', 'text')
  const [tx, ty] = await page.evaluate(() => (window as unknown as { __toClient: (a: number, b: number, c: number) => number[] }).__toClient(0, -200, 220))
  await page.mouse.click(tx, ty)
  await page.getByTestId('text-editor').fill('Brainstorm ideas')
  await page.keyboard.press('Escape')

  // Shape
  await page.keyboard.press('s')
  const [sx, sy] = await page.evaluate(() => (window as unknown as { __toClient: (a: number, b: number, c: number) => number[] }).__toClient(0, 100, 260))
  await page.mouse.move(sx, sy)
  await page.mouse.down()
  await page.mouse.move(sx + 120, sy + 80, { steps: 5 })
  await page.mouse.up()
  await waitSaved(page)
  objs = await table<Obj>(page, 'canvasObjects')
  expect(objs.map((o) => o.type).sort()).toEqual(['shape', 'stroke', 'text'])
  const shape = objs.find((o) => o.type === 'shape')!

  // Move the shape with the select tool
  await page.keyboard.press('v')
  await page.mouse.move(sx + 60, sy)
  await page.mouse.down()
  await page.mouse.move(sx + 70, sy + 10, { steps: 2 })
  await page.mouse.move(sx + 160, sy + 60, { steps: 6 })
  await page.mouse.up()
  await waitSaved(page)
  objs = await table<Obj>(page, 'canvasObjects')
  const moved = objs.find((o) => o.type === 'shape')!
  expect(moved.x).not.toBe(shape.x)

  // Undo restores the old position; redo re-applies
  await page.keyboard.press('Control+z')
  await waitSaved(page)
  expect((await table<Obj>(page, 'canvasObjects')).find((o) => o.type === 'shape')!.x).toBeCloseTo(shape.x, 3)
  await page.keyboard.press('Control+Shift+z')
  await waitSaved(page)
  expect((await table<Obj>(page, 'canvasObjects')).find((o) => o.type === 'shape')!.x).toBeCloseTo(moved.x, 3)

  // Zoom (ctrl+wheel) and pan (wheel) don't change stored world positions
  const before = JSON.stringify((await table<Obj>(page, 'canvasObjects')).map((o) => [o.id, o.x, o.y]).sort())
  await page.mouse.move(600, 400)
  await page.keyboard.down('Control')
  await page.mouse.wheel(0, -120)
  await page.keyboard.up('Control')
  await page.mouse.wheel(80, 40)
  await page.waitForTimeout(300)
  await expect(page.getByTitle('Reset to 100%')).not.toHaveText('100%')

  // Reload: positions and content preserved
  await page.reload()
  await expect(page.locator('[data-testid=canvas] canvas').first()).toBeVisible()
  await page.waitForTimeout(500)
  const after = JSON.stringify((await table<Obj>(page, 'canvasObjects')).map((o) => [o.id, o.x, o.y]).sort())
  expect(after).toBe(before)
  expect((await table<Obj>(page, 'canvasObjects')).find((o) => o.type === 'text')!.data.text).toBe('Brainstorm ideas')
  expect(errors).toEqual([])
})

test('eraser: whole-stroke and partial erase edit the stroke model (not white paint)', async ({ page }) => {
  await freshApp(page, '/workspace')
  await page.getByRole('button', { name: 'New board' }).first().click()
  await expect(page.getByTestId('editor')).toHaveAttribute('data-ready', 'true')
  await page.waitForTimeout(500)
  await installPointer(page)
  await drawLocal(page, 0, [-200, 0], [200, 0])
  await drawLocal(page, 0, [-200, 80], [200, 80])
  await waitSaved(page)
  await page.keyboard.press('e')
  await drawLocal(page, 0, [0, -30], [0, 30])
  await waitSaved(page)
  expect((await table(page, 'canvasObjects')).length).toBe(1)
  await page.getByRole('radio', { name: 'Partial' }).click()
  await drawLocal(page, 0, [0, 50], [0, 110])
  await waitSaved(page)
  // the remaining stroke is split into two pieces
  expect((await table(page, 'canvasObjects')).length).toBe(2)
})

test('pinch zoom with two fingers', async ({ page }) => {
  await freshApp(page, '/workspace')
  await page.getByRole('button', { name: 'New board' }).first().click()
  await expect(page.getByTestId('editor')).toHaveAttribute('data-ready', 'true')
  await page.waitForTimeout(500)
  await page.evaluate(() => {
    const els = document.querySelectorAll('[data-testid=canvas] canvas')
    const el = els[els.length - 1]
    const f = (n: string, id: number, x: number, y: number) => el.dispatchEvent(new PointerEvent(n, { bubbles: true, pointerId: id, pointerType: 'touch', clientX: x, clientY: y, buttons: 1 }))
    f('pointerdown', 1, 500, 400)
    f('pointerdown', 2, 700, 400)
    for (let i = 1; i <= 10; i++) {
      f('pointermove', 1, 500 - i * 10, 400)
      f('pointermove', 2, 700 + i * 10, 400)
    }
    f('pointerup', 1, 400, 400)
    f('pointerup', 2, 800, 400)
  })
  await expect(page.getByTitle('Reset to 100%')).toHaveText('200%')
})

test('strokes can be selected by tap and by lasso, then deleted', async ({ page }) => {
  await freshApp(page, '/workspace')
  await page.getByRole('button', { name: 'New board' }).first().click()
  await expect(page.getByTestId('editor')).toHaveAttribute('data-ready', 'true')
  await page.waitForTimeout(500)
  await installPointer(page)
  await drawLocal(page, 0, [-200, 100], [200, 100])
  await drawLocal(page, 0, [-200, 200], [200, 200])
  await waitSaved(page)
  // tap on a thin stroke with the select tool
  await page.keyboard.press('v')
  const [x, y] = await page.evaluate(() => (window as unknown as { __toClient: (a: number, b: number, c: number) => number[] }).__toClient(0, 0, 103))
  await page.mouse.click(x, y)
  await expect(page.getByText('1 selected')).toBeVisible()
  // lasso both
  await page.keyboard.press('l')
  const loop: number[][] = []
  for (let i = 0; i <= 40; i++) {
    const a = (i / 40) * Math.PI * 2
    loop.push(await page.evaluate(([px, py]) => (window as unknown as { __toClient: (a: number, b: number, c: number) => number[] }).__toClient(0, px, py), [Math.cos(a) * 320, 150 + Math.sin(a) * 160] as const))
  }
  await page.evaluate((pts) => (window as unknown as { __ptr: (a: string, b: number, c: number[][]) => void }).__ptr('pen', 5, pts), loop)
  await expect(page.getByText('2 selected')).toBeVisible()
  await page.keyboard.press('Delete')
  await waitSaved(page)
  expect(await table(page, 'canvasObjects')).toHaveLength(0)
})
