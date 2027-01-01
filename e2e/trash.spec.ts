import { expect, test, type Page } from '@playwright/test'
import { freshApp, table } from './helpers'

/* Recycle Bin: deleted notebooks / folders / notes / boards stay 30 days and can be restored. */
type Doc = { id: string; title: string; folderId?: string }
type Trash = { id: string; kind: string; name: string; deletedAt: string }

async function newNotebook(page: Page, title: string) {
  await page.getByRole('button', { name: 'New notebook' }).first().click()
  await page.getByPlaceholder('Title', { exact: true }).fill(title)
  await page.getByRole('button', { name: 'Create' }).click()
  await expect(page).toHaveURL(/#\/doc\//)
  await page.goto('/#/documents')
}

test('delete → Recycle Bin → restore; delete for good; folder goes with its documents', async ({ page }) => {
  await freshApp(page, '/documents')
  await newNotebook(page, 'Bio')
  await newNotebook(page, 'Chem')

  // delete a notebook: it leaves the library and waits in the bin
  await page.getByTestId('select-docs').click()
  await page.getByRole('button', { name: 'Select Bio' }).click()
  await page.getByTestId('doc-select-bar').getByRole('button', { name: 'Delete' }).click()
  await page.getByRole('button', { name: 'Delete', exact: true }).last().click()
  await expect.poll(async () => (await table<Doc>(page, 'documents')).map((d) => d.title)).toEqual(['Chem'])
  await page.goto('/#/trash')
  await expect(page.getByTestId('trash-item')).toHaveCount(1)
  await expect(page.getByTestId('trash-item')).toContainText('Bio')
  await expect(page.getByTestId('trash-item')).toContainText('30 days left')

  // restore it: back in the library, bin empty
  await page.getByRole('button', { name: 'Restore Bio' }).click()
  await expect(page.getByText('The Recycle Bin is empty')).toBeVisible()
  await expect.poll(async () => (await table<Doc>(page, 'documents')).length).toBe(2)

  // a folder goes to the bin with the documents inside it, and comes back together
  await page.goto('/#/documents')
  await page.getByTestId('new-folder').click()
  await page.getByLabel('Folder name').fill('Science')
  await page.getByLabel('Folder name').press('Enter')
  await page.getByTestId('select-docs').click()
  await page.getByRole('button', { name: 'Select Chem' }).click()
  await page.getByTestId('doc-select-bar').getByRole('button', { name: 'Move' }).click()
  await page.getByTestId('folder-option').filter({ hasText: 'Science' }).click()
  await expect.poll(async () => (await table<Doc>(page, 'documents')).filter((d) => d.folderId).length).toBe(1)
  await page.getByText('Science').first().click()
  await page.getByRole('button', { name: 'Folder options' }).click()
  await page.getByRole('button', { name: 'Delete folder' }).first().click()
  await page.getByRole('button', { name: 'Delete folder', exact: true }).last().click()
  await expect.poll(async () => (await table<Doc>(page, 'documents')).map((d) => d.title)).toEqual(['Bio'])
  expect(await table(page, 'folders')).toHaveLength(0)
  await page.goto('/#/trash')
  await expect(page.getByTestId('trash-item')).toContainText('Folder · 1 document')
  await page.getByRole('button', { name: 'Restore Science' }).click()
  await expect.poll(async () => (await table<Doc>(page, 'documents')).length).toBe(2)
  expect(await table(page, 'folders')).toHaveLength(1)

  // delete for good: gone from the bin and from the device
  await page.goto('/#/documents')
  await page.getByTestId('select-docs').click()
  await page.getByRole('button', { name: 'Select Bio' }).click()
  await page.getByTestId('doc-select-bar').getByRole('button', { name: 'Delete' }).click()
  await page.getByRole('button', { name: 'Delete', exact: true }).last().click()
  await page.goto('/#/trash')
  await page.getByRole('button', { name: 'Delete Bio for good' }).click()
  await page.getByRole('button', { name: 'Delete', exact: true }).last().click()
  await expect(page.getByText('The Recycle Bin is empty')).toBeVisible()
  await expect.poll(async () => (await table<Doc>(page, 'documents')).map((d) => d.title)).toEqual(['Chem'])
})

test('items older than 30 days are removed for good when Samut starts', async ({ page }) => {
  await freshApp(page, '/documents')
  await newNotebook(page, 'Old notes')
  await page.getByTestId('select-docs').click()
  await page.getByRole('button', { name: 'Select Old notes' }).click()
  await page.getByTestId('doc-select-bar').getByRole('button', { name: 'Delete' }).click()
  await page.getByRole('button', { name: 'Delete', exact: true }).last().click()
  await expect.poll(async () => (await table<Trash>(page, 'trash')).length).toBe(1)
  // pretend it was deleted 31 days ago
  await page.evaluate(
    () =>
      new Promise<void>((resolve, reject) => {
        const open = indexedDB.open('orbit')
        open.onsuccess = () => {
          const tx = open.result.transaction('trash', 'readwrite')
          const store = tx.objectStore('trash')
          const all = store.getAll()
          all.onsuccess = () => {
            for (const t of all.result) store.put({ ...t, deletedAt: new Date(Date.now() - 31 * 86_400_000).toISOString() })
          }
          tx.oncomplete = () => (open.result.close(), resolve())
          tx.onerror = () => reject(tx.error)
        }
      }),
  )
  await page.reload()
  await expect.poll(async () => (await table<Trash>(page, 'trash')).length).toBe(0)
})

test('a deleted recording waits in the Recycle Bin and comes back with its audio', async ({ page }) => {
  await freshApp(page, '/trash')
  await page.evaluate(async () => {
    const { db } = await import('/src/db/db.ts')
    const { deleteRecording } = await import('/src/features/recording/recorder.ts')
    const now = new Date().toISOString()
    await db.files.add({ id: 'aud1', name: 'recording', type: 'audio/mp4', size: 3, blob: new Blob(['abc']), createdAt: now })
    const r = { id: 'rec1', ownerKey: 'doc1', fileId: 'aud1', title: 'Lecture audio', startedAt: Date.now(), durationMs: 5000, createdAt: now, updatedAt: now }
    await db.recordings.add(r)
    await deleteRecording(r)
  })
  await expect.poll(async () => (await table<{ id: string }>(page, 'recordings')).length).toBe(0)
  await expect(page.getByTestId('trash-item')).toHaveCount(1)
  await expect(page.getByTestId('trash-item')).toContainText('Lecture audio')
  await expect(page.getByTestId('trash-item')).toContainText('Recording')
  await page.getByTestId('trash-item').getByRole('button', { name: /Restore/ }).click()
  await expect.poll(async () => (await table<{ id: string }>(page, 'recordings')).map((r) => r.id)).toEqual(['rec1'])
  expect((await table<{ id: string }>(page, 'files')).map((f) => f.id)).toContain('aud1')
})
