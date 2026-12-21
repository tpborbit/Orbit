import { expect, test } from '@playwright/test'
import { freshApp } from './helpers'

// A heavy user's library: 600 notebooks (30 pages each) and 3000 tasks. Library, Today and Tasks must open fast.
test('a big library opens quickly', async ({ page }) => {
  test.setTimeout(180_000)
  await freshApp(page, '/documents')
  await page.evaluate(
    () =>
      new Promise<void>((res, rej) => {
        const req = indexedDB.open('orbit')
        req.onsuccess = () => {
          const db = req.result
          const tx = db.transaction(['documents', 'tasks'], 'readwrite')
          const now = new Date().toISOString()
          for (let i = 0; i < 600; i++)
            tx.objectStore('documents').put({
              id: `perf-doc-${i}`, title: `Lecture ${i} pharmacology`, kind: 'notebook', favorite: i % 50 === 0, paper: 'white', isPlanner: false,
              pages: Array.from({ length: 30 }, (_, k) => ({ id: `p${i}-${k}`, source: { kind: 'template', template: 'lined' }, width: 595, height: 842, rotation: 0 })),
              createdAt: now, updatedAt: new Date(Date.now() - i * 60000).toISOString(),
            })
          for (let i = 0; i < 3000; i++)
            tx.objectStore('tasks').put({ id: `perf-task-${i}`, title: `Task ${i}`, description: '', manualMinutes: 0, subtasks: [], status: i % 3 ? 'todo' : 'done', priority: 'none', order: i, tags: [], createdAt: now, updatedAt: now, dueDate: new Date(Date.now() + (i % 31) * 864e5).toISOString().slice(0, 10) })
          tx.oncomplete = () => { db.close(); res() }
          tx.onerror = () => rej(tx.error)
        }
      }),
  )
  const time = async (path: string, ready: () => Promise<void>) => {
    const t = Date.now()
    await page.goto('/#' + path)
    await page.reload()
    await ready()
    return Date.now() - t
  }
  const lib = await time('/documents', () => expect(page.getByTestId('doc-card').first()).toBeVisible({ timeout: 30_000 }))
  const cards = await page.getByTestId('doc-card').count()
  // the rest follow a moment later
  await expect(page.getByTestId('doc-card')).toHaveCount(600, { timeout: 15_000 })
  const today = await time('/', () => expect(page.locator('main')).toBeVisible({ timeout: 30_000 }))
  const tasks = await time('/tasks', () => expect(page.getByText('Task 31', { exact: true }).first()).toBeVisible({ timeout: 30_000 }))
  const heap = await page.evaluate(() => (performance as unknown as { memory?: { usedJSHeapSize: number } }).memory?.usedJSHeapSize ?? 0)
  console.log(`PERF library=${lib}ms firstCards=${cards} today=${today}ms tasks=${tasks}ms heap=${Math.round(heap / 1e6)}MB`)
  expect(lib).toBeLessThan(8000)
  expect(tasks).toBeLessThan(8000)
})
