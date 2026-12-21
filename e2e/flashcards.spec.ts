import { expect, test } from '@playwright/test'
import { collectErrors, freshApp, settled } from './helpers'

test('flashcards: make a deck by pasting, study it, cards come back later', async ({ page }) => {
  const errors = await collectErrors(page)
  await freshApp(page, '/')
  const card = page.getByTestId('flashcards-card')
  await card.getByRole('button', { name: 'New deck' }).click()
  await settled(page)
  await page.getByLabel('Deck name').fill('Pharm L14')
  await page.getByLabel('Cards, one per line').fill('Atropine :: muscarinic antagonist\nยาลดไข้ – พาราเซตามอล\nnot a card')
  await page.getByRole('button', { name: 'Add 2' }).click()
  await expect(card).toContainText('2 cards to review today')
  await card.getByRole('button', { name: 'Study' }).click()
  await settled(page)
  await expect(page.getByTestId('flashcard')).toContainText('Atropine')
  await page.getByRole('button', { name: 'Show answer' }).click()
  await expect(page.getByTestId('flashcard-back')).toHaveText('muscarinic antagonist')
  await page.getByRole('button', { name: /^Good, back in/ }).click()
  await page.keyboard.press(' ')
  await page.keyboard.press('4')
  await expect(page.getByText(/2 cards reviewed/)).toBeVisible()
  await page.getByRole('button', { name: 'Done', exact: true }).click()
  await expect(card).toContainText('All caught up')
  const due = await page.evaluate(
    () =>
      new Promise<string[]>((res) => {
        const r = indexedDB.open('orbit')
        r.onsuccess = () => {
          const q = r.result.transaction('cards').objectStore('cards').getAll()
          q.onsuccess = () => res((q.result as { due: string }[]).map((c) => c.due).sort())
        }
      }),
  )
  expect(due).toHaveLength(2)
  expect(due[0] > (await page.evaluate(() => { const d = new Date(); return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}` }))).toBe(true)
  expect(errors).toEqual([])
})

test('flashcards from a typed note', async ({ page }) => {
  await freshApp(page, '/documents?tab=notes')
  await page.getByLabel('New note').click()
  await expect(page.getByTestId('note-editor')).toBeFocused()
  await page.keyboard.type('Autacoids')
  await page.keyboard.press('Enter')
  await page.keyboard.type('Histamine :: H1 H2 H3 H4 receptors')
  await page.keyboard.press('Enter')
  await page.keyboard.type('Serotonin - 5-HT')
  await page.waitForTimeout(700)
  await page.getByRole('button', { name: 'Make flashcards' }).click()
  await expect(page.getByText(/2 flashcards in “Autacoids”/)).toBeVisible()
  await page.goto('/#/')
  await expect(page.getByTestId('flashcards-card')).toContainText('Autacoids')
})

test('focus break suggests due flashcards', async ({ page }) => {
  await freshApp(page, '/')
  const card = page.getByTestId('flashcards-card')
  await card.getByRole('button', { name: 'New deck' }).click()
  await page.getByLabel('Deck name').fill('Anatomy')
  await page.getByLabel('Cards, one per line').fill('Femur :: thigh bone')
  await page.getByRole('button', { name: 'Add 1' }).click()
  await expect(card).toContainText('Anatomy')
  await page.goto('/#/focus')
  await expect(page.getByTestId('break-cards')).toHaveCount(0)
  await page.getByRole('radio', { name: 'Short break' }).click()
  await expect(page.getByTestId('break-cards')).toContainText('1 flashcard due')
  await page.getByRole('button', { name: 'Review Anatomy' }).click()
  await expect(page.getByTestId('flashcard')).toContainText('Femur')
})
