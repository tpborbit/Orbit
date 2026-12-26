import { test, expect, type Page } from '@playwright/test'
import { spawn, type ChildProcess } from 'node:child_process'
import path from 'node:path'
import { testAccount } from './helpers'

/* Android "Share → Orbit": runs against the production build, where the service worker exists. */
const BASE = 'http://127.0.0.1:4179'
let server: ChildProcess

test.beforeAll(async () => {
  server = spawn('npx', ['vite', 'preview', '--port', '4179', '--host', '127.0.0.1', '--strictPort'], { stdio: 'ignore' })
  for (let i = 0; i < 60; i++) {
    try {
      if ((await fetch(BASE)).ok) return
    } catch {
      /* not up yet */
    }
    await new Promise((r) => setTimeout(r, 500))
  }
  throw new Error('preview server did not start (run `npx vite build` first)')
})
test.afterAll(() => void server?.kill())

async function installed(page: Page) {
  await testAccount(page)
  await page.goto(BASE + '/#/')
  await page.evaluate(async () => {
    await navigator.serviceWorker.ready
  })
  await page.reload() // now controlled by the service worker
  await expect.poll(() => page.evaluate(() => !!navigator.serviceWorker.controller)).toBe(true)
}

/** what Android does: POST the shared things to the manifest's share_target action */
async function share(page: Page, fields: Record<string, string>, file?: string) {
  await page.evaluate((fields) => {
    const f = document.createElement('form')
    f.method = 'POST'
    f.action = './share-target'
    f.enctype = 'multipart/form-data'
    for (const [k, v] of Object.entries(fields)) {
      const i = document.createElement('input')
      i.name = k
      i.value = v
      f.appendChild(i)
    }
    const fi = document.createElement('input')
    fi.type = 'file'
    fi.name = 'files'
    fi.id = '__share_file'
    f.appendChild(fi)
    f.id = '__share_form'
    document.body.appendChild(f)
  }, fields)
  if (file) await page.setInputFiles('#__share_file', file)
  await page.evaluate(() => (document.getElementById('__share_form') as HTMLFormElement).submit())
}

test('manifest offers Samut as a share target for PDFs and links', async ({ request }) => {
  const m = await (await request.get(BASE + '/manifest.webmanifest')).json()
  expect(m.share_target.method).toBe('POST')
  expect(m.share_target.params.files[0].accept).toContain('application/pdf')
})

test('a PDF shared from another app asks where it goes, then opens the Import PDF dialog', async ({ page }) => {
  await installed(page)
  const pdf = path.join(process.cwd(), 'e2e/fixtures', 'planner.pdf')
  await share(page, { title: '', text: '' }, pdf)
  await expect(page).toHaveURL(/#\/documents/)
  // no notebook open → a new document; title and folder are chosen in the import dialog
  await expect(page.getByTestId('incoming-dialog')).toContainText('planner.pdf', { timeout: 15000 })
  await page.getByTestId('incoming-go').click()
  await expect(page.getByRole('dialog')).toContainText(/Import/i, { timeout: 15000 })
  await expect(page.getByRole('dialog').getByRole('textbox').first()).not.toHaveValue('')
})

test('a link shared from another app becomes a note', async ({ page }) => {
  await installed(page)
  await share(page, { title: 'Cell biology video', text: 'Watch before Friday https://youtu.be/abc123' })
  await expect(page).toHaveURL(/tab=notes&note=/)
  const ed = page.getByTestId('note-editor')
  await expect(ed.locator('h1')).toHaveText('Cell biology video')
  await expect(ed.locator('a')).toHaveAttribute('href', 'https://youtu.be/abc123')
  await expect(ed).toContainText('Watch before Friday')
})
