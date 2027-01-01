import { expect, type Page } from '@playwright/test'

const signedInPages = new WeakSet<Page>()

/**
 * A stand-in cloud account so tests get past the sign-in gate without a network.
 * `signedIn: false` leaves the device signed out (to test the gate itself).
 */
export async function testAccount(page: Page, signedIn = true) {
  if (signedInPages.has(page)) return
  signedInPages.add(page)
  await page.addInitScript((signedIn) => {
    const w = window as unknown as Record<string, unknown>
    // tests start from the plain look unless a test asks for the real first-run defaults
    if (!('__orbitFirstRunDefaults' in w)) w.__orbitFirstRunDefaults = { cute: false, pets: [] }
    if (w.__orbitSyncBackend) return
    w.__orbitSyncBackend = {
      user: async () => (signedIn ? { id: 'test-user', email: 'tester@orbit.app' } : null),
      push: async () => {},
      pull: async () => [],
      uploadFile: async () => {},
      downloadFile: async () => {
        throw new Error('offline test account')
      },
    }
  }, signedIn)
}

/** Start every test from an empty local database (signed in to a test account). */
export async function freshApp(page: Page, path = '/', opts: { signedIn?: boolean } = {}) {
  await testAccount(page, opts.signedIn ?? true)
  await page.goto('/#/settings')
  await page.evaluate(
    () =>
      new Promise<void>((res) => {
        localStorage.clear()
        const r = indexedDB.deleteDatabase('orbit')
        r.onsuccess = r.onerror = r.onblocked = () => res()
      }),
  )
  await page.goto('/#' + path)
  await page.reload()
}

export async function collectErrors(page: Page) {
  const errors: string[] = []
  page.on('pageerror', (e) => errors.push(e.message))
  page.on('console', (m) => {
    if (m.type() === 'error' && !/youtube|ytimg|oembed|ERR_|Failed to load resource/i.test(m.text())) errors.push(m.text())
  })
  return errors
}

/** Install a synthetic pointer helper (lets tests use pen pressure / touch). */
export async function installPointer(page: Page) {
  await page.evaluate(() => {
    const w = window as unknown as Record<string, unknown>
    w.__ptr = (type: string, id: number, pts: number[][]) => {
      const els = document.querySelectorAll('[data-testid=canvas] canvas')
      const el = els[els.length - 1]
      const fire = (name: string, [x, y, p]: number[]) =>
        el.dispatchEvent(
          new PointerEvent(name, { bubbles: true, cancelable: true, pointerId: id, pointerType: type, clientX: x, clientY: y, pressure: p ?? 0.5, buttons: name === 'pointerup' ? 0 : 1, button: 0, isPrimary: true }),
        )
      fire('pointerdown', pts[0])
      for (const p of pts.slice(1)) fire('pointermove', p)
      fire('pointerup', pts[pts.length - 1])
    }
    // surface-local (points) → client coordinates
    w.__toClient = (si: number, x: number, y: number) => {
      const o = (w.__orbit as { surfaces: Array<{ x: number; y: number }>; editor: () => { getViewport: () => { x: number; y: number; scale: number } } })
      const s = o.surfaces[si]
      const v = o.editor().getViewport()
      const r = document.querySelector('[data-testid=canvas]')!.getBoundingClientRect()
      return [r.left + v.x + (s.x + x) * v.scale, r.top + v.y + (s.y + y) * v.scale]
    }
  })
}

export async function drawLocal(page: Page, surface: number, from: [number, number], to: [number, number], type = 'pen') {
  const pts: number[][] = []
  for (let i = 0; i <= 30; i++) {
    const [cx, cy] = await page.evaluate(([si, x, y]) => (window as unknown as { __toClient: (a: number, b: number, c: number) => number[] }).__toClient(si, x, y), [
      surface,
      from[0] + ((to[0] - from[0]) * i) / 30,
      from[1] + ((to[1] - from[1]) * i) / 30,
    ] as const)
    pts.push([cx, cy, 0.3 + 0.5 * Math.sin((i / 30) * Math.PI)])
  }
  await page.evaluate(([t, p]) => (window as unknown as { __ptr: (a: string, b: number, c: number[][]) => void }).__ptr(t as string, 7, p as number[][]), [type, pts] as const)
}

/** Read all rows from an IndexedDB table. */
export async function table<T = Record<string, unknown>>(page: Page, name: string): Promise<T[]> {
  return page.evaluate(
    (name) =>
      new Promise<T[]>((res) => {
        const req = indexedDB.open('orbit')
        req.onsuccess = () => {
          const db = req.result
          const t = db.transaction(name).objectStore(name).getAll()
          t.onsuccess = () => {
            db.close()
            res(t.result as T[])
          }
        }
      }),
    name,
  )
}

export async function waitSaved(page: Page) {
  await expect(page.getByTestId('save-status')).toHaveAttribute('data-status', 'saved', { timeout: 5000 })
}

/** wait until opening animations (dialogs, menus) have finished, so element positions are final */
export async function settled(page: Page) {
  await page.waitForFunction(() => document.getAnimations().every((a) => a.playState !== 'running' || (a.effect?.getTiming().iterations ?? 1) === Infinity))
}

/** a section in the app's navigation: tabs or bottom bar (buttons) in the Paper look, links in the sidebar */
export const navItem = (page: Page, name: string) => {
  const nav = page.locator('[aria-label="Primary"]')
  return nav.getByRole('link', { name, exact: true }).or(nav.getByRole('button', { name, exact: true })).first()
}

/** Focus: while a session runs only the picture and the time stay; a tap brings the buttons back */
export async function wake(page: Page) {
  const show = page.getByRole('button', { name: 'Show the buttons' })
  if (await show.isVisible()) await show.click()
}
