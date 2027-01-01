import { expect, test, type Page } from '@playwright/test'
import { freshApp, table } from './helpers'

type Doc = { id: string; title: string; folderId?: string }

async function notebook(page: Page, title: string) {
  await page.getByRole('button', { name: 'New notebook' }).first().click()
  await page.getByPlaceholder('Title', { exact: true }).fill(title)
  await page.getByRole('button', { name: 'Create' }).click()
  await expect(page).toHaveURL(/#\/doc\//)
  await page.goBack()
}
async function folder(page: Page, name: string) {
  await page.getByTestId('new-folder').click()
  await page.getByLabel('Folder name').fill(name)
  await page.getByLabel('Folder name').press('Enter')
}
/** hold an element, then drag (touch) to another and let go */
async function holdDrag(page: Page, from: { x: number; y: number }, to: { x: number; y: number }) {
  const fire = (type: string, x: number, y: number) =>
    page.evaluate(
      ([type, x, y]) => {
        const t = document.elementFromPoint(x as number, y as number) ?? document.body
        t.dispatchEvent(new PointerEvent(type as string, { bubbles: true, pointerId: 5, pointerType: 'touch', clientX: x as number, clientY: y as number, buttons: type === 'pointerup' ? 0 : 1, isPrimary: true }))
      },
      [type, x, y] as const,
    )
  await fire('pointerdown', from.x, from.y)
  await page.waitForTimeout(520)
  const n = 10
  for (let i = 1; i <= n; i++) await fire('pointermove', from.x + ((to.x - from.x) * i) / n, from.y + ((to.y - from.y) * i) / n)
  await expect(page.getByTestId('doc-drag-ghost')).toBeVisible()
  await fire('pointerup', to.x, to.y)
}
const centre = async (l: ReturnType<Page['getByTestId']>) => {
  const b = (await l.boundingBox())!
  return { x: b.x + b.width / 2, y: b.y + b.height / 3 }
}

test('hold a document and drag it into a folder, then back out via the breadcrumb', async ({ page }) => {
  await freshApp(page, '/documents')
  await notebook(page, 'Biology')
  await folder(page, 'Semester 1')
  const card = page.getByTestId('doc-card').first()
  await holdDrag(page, await centre(card), await centre(page.getByTestId('folder-card')))
  await expect(page.getByText(/“Biology” moved to Semester 1/)).toBeVisible()
  await expect(page.getByTestId('doc-card')).toHaveCount(0)
  expect((await table<Doc>(page, 'documents'))[0].folderId).toBeTruthy()
  // dropping didn't open the document
  await expect(page).toHaveURL(/#\/documents/)

  // inside the folder: drag it onto "All documents" in the path
  await page.getByRole('button', { name: 'Open folder Semester 1' }).click()
  await expect(page.getByTestId('doc-card')).toHaveCount(1)
  await holdDrag(page, await centre(page.getByTestId('doc-card')), await centre(page.getByRole('navigation', { name: 'Folder path' }).getByRole('button', { name: 'Notebooks' }) as never))
  await expect(page.getByTestId('doc-card')).toHaveCount(0)
  expect((await table<Doc>(page, 'documents'))[0].folderId).toBeUndefined()
  // a quick tap still opens a document
  await page.getByRole('navigation', { name: 'Folder path' }).getByRole('button', { name: 'Notebooks' }).click()
  await page.getByTestId('doc-card').click()
  await expect(page).toHaveURL(/#\/doc\//)
})

test('Select mode: drag several picked documents into a folder at once', async ({ page }) => {
  await freshApp(page, '/documents')
  await notebook(page, 'A')
  await notebook(page, 'B')
  await folder(page, 'Exams')
  await page.getByTestId('select-docs').click()
  await page.getByRole('button', { name: 'Select A', exact: true }).click()
  await page.getByRole('button', { name: 'Select B', exact: true }).click()
  await holdDrag(page, await centre(page.getByRole('button', { name: 'Select A', exact: true })), await centre(page.getByTestId('folder-card')))
  await expect(page.getByText(/2 documents moved to Exams/)).toBeVisible()
  const docs = await table<Doc>(page, 'documents')
  expect(docs.every((d) => d.folderId)).toBe(true)
})

test('new notebook and PDF import start in the open folder, and can be changed', async ({ page }) => {
  await freshApp(page, '/documents')
  await folder(page, 'Year 1')
  await page.getByRole('button', { name: 'Open folder Year 1' }).click()
  await folder(page, 'Physics')
  await page.getByRole('button', { name: 'Open folder Physics' }).click()
  // import dialog (was mounted before the folder was opened) follows the open folder
  await page.getByTestId('import-pdf').click()
  const fc = page.waitForEvent('filechooser')
  await page.getByTestId('choose-pdf').click()
  await (await fc).setFiles('e2e/fixtures/planner.pdf')
  await expect(page.getByTestId('location-path')).toHaveText('Saving to: Documents › Year 1 › Physics')
  await page.getByTestId('import-confirm').click()
  await expect(page).toHaveURL(/#\/doc\//)
  await page.goBack()
  // notebook: defaults to the open folder, shown with its full path
  await page.getByRole('button', { name: 'New notebook' }).first().click()
  await expect(page.getByTestId('location-path')).toHaveText('Saving to: Documents › Year 1 › Physics')
  await page.getByPlaceholder('Title', { exact: true }).fill('Lab notes')
  await page.getByRole('button', { name: 'Create' }).click()
  await expect(page).toHaveURL(/#\/doc\//)
  await page.goBack()
  // change it to another folder before creating
  await page.getByRole('button', { name: 'New notebook' }).first().click()
  // "Select a Location": back up to Year 1's level and tap Year 1
  await page.getByTestId('location-back').click()
  await page.getByRole('button', { name: 'Folder Year 1' }).click()
  await expect(page.getByTestId('location-path')).toHaveText('Saving to: Documents › Year 1')
  await page.getByPlaceholder('Title', { exact: true }).fill('Timetable')
  await page.getByRole('button', { name: 'Create' }).click()
  await expect(page).toHaveURL(/#\/doc\//)
  const docs = await table<Doc>(page, 'documents')
  const folders = await table<{ id: string; name: string }>(page, 'folders')
  const id = (n: string) => folders.find((f) => f.name === n)!.id
  expect(docs.find((d) => d.title === 'Lab notes')!.folderId).toBe(id('Physics'))
  expect(docs.find((d) => d.title === 'Timetable')!.folderId).toBe(id('Year 1'))
  expect(docs.filter((d) => d.folderId === id('Physics'))).toHaveLength(2) // the PDF too
})
