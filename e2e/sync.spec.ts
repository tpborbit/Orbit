import { expect, test, type Browser, type Page } from '@playwright/test'
import { installPointer, drawLocal, table, waitSaved } from './helpers'

/* A fake cloud shared by "devices" (browser contexts): same contract as the Supabase backend. */
type Row = { tbl: string; key: string; data: unknown; deleted: boolean; rev: number; user: string }
function fakeServer() {
  const rows = new Map<string, Row>()
  const files = new Map<string, { b64: string; type: string }>()
  let rev = 0
  return {
    rows,
    files,
    handle(user: string, op: string, a: unknown, b: unknown) {
      if (op === 'push') {
        for (const r of a as Row[]) rows.set(`${user}|${r.tbl}|${r.key}`, { ...r, user, rev: ++rev })
        return null
      }
      if (op === 'pull') return [...rows.values()].filter((r) => r.user === user && r.rev > (a as number)).sort((x, y) => x.rev - y.rev).slice(0, b as number).map(({ user: _u, ...r }) => r)
      if (op === 'upload') return void files.set(`${user}/${a}`, b as { b64: string; type: string })
      if (op === 'download') return files.get(`${user}/${a}`) ?? null
      throw new Error('bad op ' + op)
    },
  }
}

async function device(browser: Browser, srv: ReturnType<typeof fakeServer>, user = 'u1', email = 'paul@example.com') {
  const ctx = await browser.newContext({ viewport: { width: 1180, height: 820 }, acceptDownloads: true })
  const page = await ctx.newPage()
  await page.exposeFunction('__srv', (u: string, op: string, a: unknown, b: unknown) => srv.handle(u, op, a, b))
  await page.addInitScript(() => ((window as unknown as Record<string, unknown>).__orbitFirstRunDefaults = { cute: false, pets: [] }))
  await page.addInitScript(
    ([user0, email0]) => {
      // a test can switch this device to another account with localStorage.__testUser = 'id|email'
      const [user, email] = (localStorage.getItem('__testUser') ?? `${user0}|${email0}`).split('|')
      const call = (op: string, a?: unknown, b?: unknown) => (window as unknown as { __srv: (u: string, o: string, a?: unknown, b?: unknown) => Promise<unknown> }).__srv(user, op, a, b)
      const toB64 = (blob: Blob) =>
        new Promise<string>((res) => {
          const r = new FileReader()
          r.onload = () => res(String(r.result).split(',')[1] ?? '')
          r.readAsDataURL(blob)
        })
      ;(window as unknown as Record<string, unknown>).__orbitSyncBackend = {
        user: async () => ({ id: user, email }),
        push: (rows: unknown) => call('push', JSON.parse(JSON.stringify(rows))),
        pull: (since: number, limit: number) => call('pull', since, limit),
        uploadFile: async (id: string, blob: Blob) => call('upload', id, { b64: await toB64(blob), type: blob.type }),
        downloadFile: async (id: string) => {
          const f = (await call('download', id)) as { b64: string; type: string } | null
          if (!f) throw new Error('missing file')
          return new Blob([Uint8Array.from(atob(f.b64), (c) => c.charCodeAt(0))], { type: f.type })
        },
      }
    },
    [user, email] as const,
  )
  await page.goto('/#/')
  return page
}
const syncNow = async (page: Page) => {
  await page.goto('/#/settings?section=account')
  await expect(page.getByTestId('account-email')).toBeVisible()
  await page.getByTestId('sync-now').click()
  await expect(page.getByTestId('settings-page')).toHaveText(/Up to date/, { timeout: 15000 })
}

test('two devices: notebook, ink and PDF sync; edits and deletions flow back; settings not overwritten', async ({ browser }) => {
  const srv = fakeServer()
  // device A: import a PDF, write on it, change a setting
  const a = await device(browser, srv)
  await a.goto('/#/settings')
  await a.getByTestId('style-picker').getByRole('radio', { name: 'Cute' }).click()
  await a.goto('/#/documents')
  await a.getByTestId('import-pdf').click()
  const fc = a.waitForEvent('filechooser')
  await a.getByTestId('choose-pdf').click()
  await (await fc).setFiles('e2e/fixtures/planner.pdf')
  await a.getByTestId('import-confirm').click()
  await expect(a.getByTestId('editor')).toHaveAttribute('data-ready', 'true')
  await installPointer(a)
  await a.keyboard.press('p')
  await drawLocal(a, 0, [100, 300], [300, 340])
  await waitSaved(a)
  await syncNow(a)
  expect([...srv.files.keys()].length).toBeGreaterThan(0) // the PDF bytes are in the cloud

  // device B (fresh): signs in → gets everything, keeps the account's settings
  const b = await device(browser, srv)
  await b.goto('/#/settings?section=account')
  await expect(b.getByTestId('settings-page')).toHaveText(/Up to date/, { timeout: 15000 })
  await expect(b.locator('html')).toHaveClass(/\bcute\b/) // A's setting arrived, not B's defaults
  const docs = await table<{ id: string; title: string; fileId?: string }>(b, 'documents')
  expect(docs.map((d) => d.title)).toEqual(['Test Planner 2026'])
  expect((await table<{ type: string }>(b, 'canvasObjects')).filter((o) => o.type === 'stroke')).toHaveLength(1)
  const file = (await table<{ id: string; size: number }>(b, 'files')).find((f) => f.id === docs[0].fileId)
  expect(file).toBeTruthy()
  // the PDF opens on device B
  await b.goto(`/#/doc/${docs[0].id}`)
  await expect(b.getByTestId('editor')).toHaveAttribute('data-ready', 'true')

  // B renames it and creates a task; A sees both
  await b.getByLabel('Document title').fill('Renamed on B')
  await b.getByLabel('Document title').press('Enter')
  await b.goto('/#/tasks')
  await b.getByLabel('Add a task').fill('From iPad B')
  await b.getByLabel('Add a task').press('Enter')
  await syncNow(b)
  await syncNow(a)
  expect((await table<{ title: string }>(a, 'documents'))[0].title).toBe('Renamed on B')
  expect((await table<{ title: string }>(a, 'tasks')).map((t) => t.title)).toContain('From iPad B')

  // A deletes the stroke → gone on B
  await a.evaluate(async () => {
    const req = indexedDB.open('orbit')
    await new Promise((r) => (req.onsuccess = r))
    const dbx = req.result
    const tx = dbx.transaction('canvasObjects', 'readonly')
    const all: Array<{ id: string; type: string }> = await new Promise((r) => {
      const q = tx.objectStore('canvasObjects').getAll()
      q.onsuccess = () => r(q.result)
    })
    ;(window as unknown as { __strokeId: string }).__strokeId = all.find((o) => o.type === 'stroke')!.id
    dbx.close()
  })
  await a.goto(`/#/doc/${docs[0].id}`)
  await expect(a.getByTestId('editor')).toHaveAttribute('data-ready', 'true')
  await a.evaluate(() => {
    const w = window as unknown as { __orbit: { store: { getState: () => { select: (ids: string[]) => void } } }; __strokeId: string }
    w.__orbit.store.getState().select([w.__strokeId])
  })
  await a.keyboard.press('Delete')
  await waitSaved(a)
  await syncNow(a)
  await syncNow(b)
  expect((await table<{ type: string }>(b, 'canvasObjects')).filter((o) => o.type === 'stroke')).toHaveLength(0)
})

test('signing in with a different account asks before mixing notebooks', async ({ browser }) => {
  const srv = fakeServer()
  const page = await device(browser, srv, 'u1', 'first@example.com')
  await page.goto('/#/documents')
  await page.getByRole('button', { name: 'New notebook' }).first().click()
  await page.getByPlaceholder('Title', { exact: true }).fill('Private')
  await page.getByRole('button', { name: 'Create' }).click()
  await expect(page).toHaveURL(/#\/doc\//)
  await syncNow(page)
  // same device, now another account
  await page.evaluate(() => localStorage.setItem('__testUser', 'u2|second@example.com'))
  await page.reload()
  await page.goto('/#/settings?section=account')
  await expect(page.getByTestId('sync-choose')).toBeVisible()
  expect([...srv.rows.values()].filter((r) => r.user === 'u2')).toHaveLength(0) // nothing uploaded yet
  await page.getByRole('button', { name: 'Start empty on this device' }).click()
  await page.getByRole('button', { name: 'Remove from device' }).click()
  await expect(page.getByTestId('settings-page')).toHaveText(/Up to date/, { timeout: 15000 })
  await expect.poll(async () => (await table(page, 'documents')).length).toBe(0)
  expect([...srv.rows.values()].some((r) => r.user === 'u1' && r.tbl === 'documents')).toBe(true) // first account untouched
})

test('leaving the app uploads and syncs right away (does not wait for the 30 s timer)', async ({ browser }) => {
  const srv = fakeServer()
  let pulls = 0
  const handle = srv.handle.bind(srv)
  srv.handle = (u, op, a, b) => ((op === 'pull' && pulls++), handle(u, op, a, b))
  const a = await device(browser, srv)
  await syncNow(a)
  const before = pulls
  // the person switches to another app
  await a.evaluate(() => {
    Object.defineProperty(document, 'visibilityState', { configurable: true, get: () => 'hidden' })
    document.dispatchEvent(new Event('visibilitychange'))
  })
  await expect.poll(() => pulls, { timeout: 3000 }).toBeGreaterThan(before)
  await a.context().close()
})

test('a file that failed to download is retried until this device has its offline copy (also after a reload)', async ({ browser }) => {
  const srv = fakeServer()
  const a = await device(browser, srv)
  await a.goto('/#/documents')
  await a.getByTestId('import-pdf').click()
  const fc = a.waitForEvent('filechooser')
  await a.getByTestId('choose-pdf').click()
  await (await fc).setFiles('e2e/fixtures/planner.pdf')
  await a.getByTestId('import-confirm').click()
  await expect(a.getByTestId('editor')).toHaveAttribute('data-ready', 'true')
  await syncNow(a)

  // device B: the network drops during every file download at first
  let failing = true
  const handle = srv.handle.bind(srv)
  srv.handle = (u, op, x, y) => (op === 'download' && failing ? null : handle(u, op, x, y))
  const b = await device(browser, srv)
  await b.goto('/#/settings?section=account')
  await expect(b.getByTestId('sync-notice')).toContainText('1 file still downloading', { timeout: 15000 })
  const docs = await table<{ fileId?: string }>(b, 'documents')
  expect((await table<{ id: string }>(b, 'files')).find((f) => f.id === docs[0].fileId)).toBeFalsy()

  // reload (the list of missing files is kept), the network is back, next sync fetches it
  await b.reload()
  failing = false
  await syncNow(b)
  await expect(b.getByTestId('sync-notice')).toHaveCount(0)
  expect((await table<{ id: string }>(b, 'files')).find((f) => f.id === docs[0].fileId)).toBeTruthy()
  await a.context().close()
  await b.context().close()
})
