import { expect, test } from '@playwright/test'
import { collectErrors, freshApp, settled } from './helpers'

test('flashcards quiz: four answers, right and wrong shown, score at the end', async ({ page }) => {
  const errors = await collectErrors(page)
  await freshApp(page, '/')
  const card = page.getByTestId('flashcards-card')
  await card.getByRole('button', { name: 'New deck' }).click()
  await settled(page)
  await page.getByLabel('Deck name').fill('ANS drugs')
  await page.getByLabel('Cards, one per line').fill('Atropine :: antimuscarinic\nPropranolol :: beta blocker\nSalbutamol :: beta-2 agonist\nPilocarpine :: muscarinic agonist')
  await page.getByRole('button', { name: 'Add 4' }).click()
  await card.getByText('ANS drugs').click()
  await settled(page)
  await page.getByTestId('deck-quiz').click()
  await settled(page)
  for (let i = 0; i < 4; i++) {
    const front = (await page.getByTestId('quiz-front').textContent())!.trim()
    const right = { Atropine: 'antimuscarinic', Propranolol: 'beta blocker', Salbutamol: 'beta-2 agonist', Pilocarpine: 'muscarinic agonist' }[front]!
    const options = page.locator('[data-testid^="quiz-option-"]')
    await expect(options).toHaveCount(4)
    // the first question answered wrong, the rest right
    const texts = await options.allTextContents()
    const pick = i === 0 ? texts.findIndex((t) => !t.includes(right)) : texts.findIndex((t) => t.endsWith(right) || t.slice(1) === right)
    await options.nth(pick).click()
    await page.getByTestId('quiz-next').click()
  }
  await expect(page.getByTestId('quiz-score')).toContainText('3 of 4 right')
  await expect(page.getByTestId('quiz-score')).toContainText('The 1 you missed')
  expect(errors).toEqual([])
})

test('study log: a line learned today is kept and can be removed', async ({ page }) => {
  const errors = await collectErrors(page)
  await freshApp(page, '/')
  const log = page.getByTestId('study-log')
  await expect(log).toContainText('focused')
  await page.getByTestId('study-log-add').fill('Histamine H1 → itching and bronchoconstriction')
  await page.getByTestId('study-log-add').press('Enter')
  await expect(log).toContainText('Histamine H1 → itching')
  await page.reload()
  await expect(page.getByTestId('study-log')).toContainText('Histamine H1 → itching')
  await page.getByRole('button', { name: /^Remove “Histamine/ }).click()
  await expect(page.getByTestId('study-log')).not.toContainText('Histamine H1')
  expect(errors).toEqual([])
})
