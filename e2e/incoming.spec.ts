import { expect, test, type Page } from '@playwright/test'
import { readFileSync } from 'node:fs'
import { freshApp, settled, table } from './helpers'

/* A PDF / picture shared to Orbit (Share, "Open in Orbit"): choose where it goes. */
type Doc = { id: string; title: string; folderId?: string; pages: { id: string; source: { kind: string; fileId?: string } }[] }

async function share(page: Page, kind: 'png' | 'pdf') {
  const b64 = kind === 'pdf' ? readFileSync('e2e/fixtures/planner.pdf').toString('base64') : ''
  await page.evaluate(
    async ({ kind, b64 }) => {
      let file: File
      if (kind === 'pdf') file = new File([Uint8Array.from(atob(b64), (c) => c.charCodeAt(0))], 'Worksheet.pdf', { type: 'application/pdf' })
      else {
        const c = document.createElement('canvas')
        c.width = 400
        c.height = 300
        c.getContext('2d')!.fillRect(0, 0, 400, 300)
        file = new File([await new Promise<Blob>((r) => c.toBlob((b) => r(b!), 'image/png'))], 'Board photo.png', { type: 'image/png' })
      }
      const m = await import('/src/features/share/SharedPage.tsx' as string)
      await m.openSharedFile(file)
    },
    { kind, b64 },
  )
  await expect(page.getByTestId('incoming-dialog')).toBeVisible()
  await settled(page)
}

test('shared picture / PDF: add to the open notebook (after this page, at the end) or as a new notebook in a folder', async ({ page }) => {
  await freshApp(page, '/documents')
  await page.getByRole('button', { name: 'New notebook' }).first().click()
  await page.getByPlaceholder('Title', { exact: true }).fill('Bio')
  await page.getByRole('button', { name: 'Create' }).click()
  await expect(page).toHaveURL(/#\/doc\//)
  await expect(page.getByTestId('editor')).toHaveAttribute('data-ready', 'true')
  const before = (await table<Doc>(page, 'documents'))[0]

  // a picture → after the page you're on (page 1) → a new page 2 holding the picture
  await share(page, 'png')
  await expect(page.getByTestId('incoming-dialog')).toContainText('Add to “Bio”')
  await expect(page.getByTestId('incoming-dialog')).toContainText('page 1 of 10')
  await page.getByRole('radio', { name: 'After this page', exact: true }).click()
  await page.getByTestId('incoming-go').click()
  await expect.poll(async () => (await table<Doc>(page, 'documents'))[0].pages.length).toBe(11)
  const d1 = (await table<Doc>(page, 'documents'))[0]
  expect(d1.pages[0].id).toBe(before.pages[0].id)
  const newPage = d1.pages[1]
  expect(newPage.source.kind).toBe('template')
  const objs = await table<{ ownerId: string; type: string }>(page, 'canvasObjects')
  expect(objs.filter((o) => o.ownerId === `${d1.id}:${newPage.id}` && o.type === 'image')).toHaveLength(1)

  // a PDF → at the end
  await share(page, 'pdf')
  await page.getByRole('radio', { name: 'At the end', exact: true }).click()
  await page.getByTestId('incoming-go').click()
  await expect.poll(async () => (await table<Doc>(page, 'documents'))[0].pages.length).toBeGreaterThan(11)
  const d2 = (await table<Doc>(page, 'documents'))[0]
  expect(d2.pages.slice(0, 11).map((p) => p.id)).toEqual(d1.pages.map((p) => p.id))
  expect(d2.pages.slice(11).every((p) => p.source.kind === 'pdf' && !!p.source.fileId)).toBe(true)

  // a picture as a new notebook, in a folder
  await page.goto('/#/documents')
  await page.getByTestId('new-folder').click()
  await page.getByLabel('Folder name').fill('Photos')
  await page.getByLabel('Folder name').press('Enter')
  await share(page, 'png')
  await expect(page.getByTestId('incoming-title')).toHaveValue('Board photo')
  await page.getByRole('dialog').getByRole('button', { name: 'Folder Photos' }).click()
  await page.getByTestId('incoming-go').click()
  await expect(page).toHaveURL(/#\/doc\//)
  const folder = (await table<{ id: string; name: string }>(page, 'folders')).find((f) => f.name === 'Photos')!
  const made = (await table<Doc>(page, 'documents')).find((d) => d.title === 'Board photo')!
  expect(made.folderId).toBe(folder.id)
  expect(made.pages).toHaveLength(1)
})
