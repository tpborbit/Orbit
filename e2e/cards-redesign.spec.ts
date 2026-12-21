import { expect, test } from '@playwright/test'
import initSqlJs from 'sql.js'
import { zipSync } from 'fflate'
import { collectErrors, freshApp, settled } from './helpers'

/** a tiny Anki deck (Basic, a sub-deck, a learnt card) */
async function apkg(): Promise<Buffer> {
  const SQL = await initSqlJs()
  const d = new SQL.Database()
  d.run(`CREATE TABLE col (id integer primary key, crt integer, mod integer, scm integer, ver integer, dty integer, usn integer, ls integer, conf text, models text, decks text, dconf text, tags text);
CREATE TABLE notes (id integer primary key, guid text, mid integer, mod integer, usn integer, tags text, flds text, sfld integer, csum integer, flags integer, data text);
CREATE TABLE cards (id integer primary key, nid integer, did integer, ord integer, mod integer, usn integer, type integer, queue integer, due integer, ivl integer, factor integer, reps integer, lapses integer, left integer, odue integer, odid integer, flags integer, data text);`)
  const models = { 1: { name: 'Basic', type: 0, flds: [{ name: 'Front', ord: 0 }, { name: 'Back', ord: 1 }], tmpls: [{ ord: 0, qfmt: '{{Front}}', afmt: '{{FrontSide}}<hr id=answer>{{Back}}' }] } }
  d.run('insert into col values (1, ?, 0, 0, 11, 0, 0, 0, "{}", ?, ?, "{}", "{}")', [Math.floor(Date.now() / 1000), JSON.stringify(models), JSON.stringify({ 10: { name: 'Biochem::Glycolysis' } })])
  const rows: Array<[string, string]> = [
    ['Rate-limiting enzyme of glycolysis', 'PFK-1'],
    ['Glucokinase is found in', 'liver, pancreatic β cells'],
    ['Km of hexokinase', 'low (high affinity)'],
  ]
  rows.forEach(([f, b], i) => {
    d.run('insert into notes values (?, ?, 1, 0, 0, "", ?, ?, 0, 0, "")', [100 + i, `g${i}`, `${f}\x1f${b}`, f])
    d.run('insert into cards values (?, ?, 10, 0, 0, 0, 0, 0, ?, 0, 0, 0, 0, 0, 0, 0, 0, "")', [1000 + i, 100 + i, i])
  })
  const col = d.export()
  d.close()
  return Buffer.from(zipSync({ 'collection.anki2': col, media: new TextEncoder().encode('{}') }))
}

test('flashcards redesign: Anki import with a preview, decks as stacks at the bottom of Today', async ({ page }) => {
  const errors = await collectErrors(page)
  await page.setViewportSize({ width: 1180, height: 820 })
  await freshApp(page, '/')
  await page.getByTestId('cards-import-open').click()
  await settled(page)
  await expect(page.getByTestId('cards-import-options')).toBeVisible()
  await page.screenshot({ path: 'test-results/cards-import-options.png' })
  const fc = page.waitForEvent('filechooser')
  await page.getByTestId('cards-import-anki').click()
  await (await fc).setFiles([{ name: 'Biochem pathways.apkg', mimeType: 'application/octet-stream', buffer: await apkg() }])
  await expect(page.getByTestId('cards-import-preview')).toContainText('3 cards')
  await expect(page.getByTestId('cards-import-preview')).toContainText('PFK-1')
  await page.screenshot({ path: 'test-results/cards-import-preview.png' })
  await page.getByTestId('cards-import-confirm').click()
  const card = page.getByTestId('flashcards-card')
  await expect(card).toContainText('3 cards to review today')
  await expect(card.getByTestId('deck-stack')).toContainText('Biochem · Glycolysis')
  await card.scrollIntoViewIfNeeded()
  await page.screenshot({ path: 'test-results/cards-today.png', fullPage: true })
  // flashcards is the last section of Today
  const last = await page.evaluate(() => {
    const secs = [...document.querySelectorAll('section h2, section [data-section-title], h2')].map((e) => e.textContent?.trim() ?? '')
    return secs.filter(Boolean).pop()
  })
  expect(last).toMatch(/Flashcards/i)
  expect(errors).toEqual([])
})

test('exams live on Tasks; Today shows the next one as a pill', async ({ page }) => {
  await page.setViewportSize({ width: 1180, height: 820 })
  await freshApp(page, '/tasks')
  await page.getByTestId('add-exam').click()
  await page.getByPlaceholder('Pharmacology 15 jan').fill('Pharmacology in 12 days')
  await page.getByRole('button', { name: 'Add exam' }).click()
  await expect(page.getByTestId('exams-card')).toContainText('Pharmacology')
  await expect(page.getByTestId('exams-card')).toContainText('12')
  await page.screenshot({ path: 'test-results/tasks-exams.png' })
  await page.goto('/#/')
  await expect(page.getByTestId('next-exam-pill')).toContainText('Pharmacology in 12 days')
  await expect(page.getByTestId('exams-card')).toHaveCount(0)
  await page.getByTestId('next-exam-pill').click()
  await expect(page).toHaveURL(/#\/tasks/)
})
