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
    pages: [] as Array<{ user: string; page: Page }>,
    handle(user: string, op: string, a: unknown, b: unknown, from?: Page) {
      if (op === 'ping') {
        // live: nudge the account's other devices
        for (const d of this.pages) if (d.user === user && d.page !== from) void d.page.evaluate(() => (window as unknown as { __orbitPing?: () => void }).__orbitPing?.()).catch(() => {})
        return null
      }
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
  await page.exposeFunction('__srv', (u: string, op: string, a: unknown, b: unknown) => srv.handle(u, op, a, b, page))
  srv.pages.push({ user, page })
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
        subscribe: (cb: () => void) => {
          ;(window as unknown as { __orbitPing?: () => void }).__orbitPing = cb
          return () => {}
        },
        ping: () => void call('ping'),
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

type W = { __toClient: (s: number, x: number, y: number) => number[]; __ptr: (t: string, id: number, pts: number[][]) => void; __orbit: { store: { getState: () => { objects: Record<string, { type: string }> } } } }

test('live notes: ink written on one device appears on the other while the note is open', async ({ browser }) => {
  const srv = fakeServer()
  const a = await device(browser, srv)
  await a.goto('/#/documents')
  await a.getByRole('button', { name: 'New notebook' }).first().click()
  await a.getByRole('button', { name: 'Create' }).click()
  await expect(a.getByTestId('editor')).toHaveAttribute('data-ready', 'true')
  const url = a.url()
  // the notebook reaches device B; B opens it
  await expect.poll(() => [...srv.rows.values()].some((r) => r.tbl === 'documents'), { timeout: 15000 }).toBe(true)
  const b = await device(browser, srv)
  await expect.poll(async () => (await table(b, 'documents')).length, { timeout: 15000 }).toBe(1)
  await b.goto(url.slice(url.indexOf('#')).replace(/^/, '/'))
  await expect(b.getByTestId('editor')).toHaveAttribute('data-ready', 'true')
  const strokesOn = (p: Page) => p.evaluate(() => Object.values((window as unknown as W).__orbit.store.getState().objects).filter((o) => o.type === 'stroke').length)
  expect(await strokesOn(b)).toBe(0)
  // A writes — B sees it within a couple of seconds, without reloading or tapping sync
  await installPointer(a)
  await drawLocal(a, 0, [100, 300], [300, 340])
  const t0 = Date.now()
  await expect.poll(() => strokesOn(b), { timeout: 8000, intervals: [100] }).toBe(1)
  expect(Date.now() - t0).toBeLessThan(5000)
  // and the other way round, plus deletions
  await installPointer(b)
  await drawLocal(b, 0, [100, 400], [300, 420])
  await expect.poll(() => strokesOn(a), { timeout: 8000, intervals: [100] }).toBe(2)
  await b.keyboard.press('Meta+z')
  await b.keyboard.press('Control+z')
  await expect.poll(() => strokesOn(a), { timeout: 8000, intervals: [100] }).toBe(1)
})

test('live typed notes: text and handwriting from one device appear on the other', async ({ browser }) => {
  const srv = fakeServer()
  const a = await device(browser, srv)
  await a.goto('/#/documents?tab=notes')
  await a.getByLabel('New note').click()
  await expect(a.getByTestId('note-editor')).toBeFocused()
  await a.keyboard.type('Shared note')
  await expect.poll(() => [...srv.rows.values()].some((r) => r.tbl === 'notes' && (r.data as { title?: string }).title === 'Shared note'), { timeout: 15000 }).toBe(true)
  const id = [...srv.rows.values()].find((r) => r.tbl === 'notes')!.key
  const b = await device(browser, srv)
  await expect.poll(async () => (await table(b, 'notes')).length, { timeout: 15000 }).toBe(1)
  await b.goto(`/#/documents?tab=notes&note=${id}`)
  await expect(b.getByTestId('note-editor').locator('h1')).toHaveText('Shared note')
  // A keeps typing and writes with Markup — B sees both without reloading
  await a.keyboard.press('Enter')
  await a.keyboard.type('From the iPad')
  await a.getByTestId('note-markup').click()
  const box = (await a.getByTestId('note-ink').boundingBox())!
  await a.mouse.move(box.x + 30, box.y + 120)
  await a.mouse.down()
  await a.mouse.move(box.x + 160, box.y + 150, { steps: 6 })
  await a.mouse.up()
  await expect(b.getByTestId('note-editor')).toContainText('From the iPad', { timeout: 8000 })
  await expect(b.getByTestId('note-ink').locator('path')).toHaveCount(1, { timeout: 8000 })
})
