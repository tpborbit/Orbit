import { expect, test } from '@playwright/test'
import { freshApp, table } from './helpers'

type Video = { id: string; videoId: string; favorite: boolean }
type Playlist = { name: string; videoIds: string[] }

test('study with me: add, reject invalid, favourite, playlist, playback fallback', async ({ page }) => {
  // No network to YouTube in tests: block it so we exercise the failure path deterministically.
  await page.route(/youtube\.com|ytimg\.com|youtube-nocookie\.com/, (r) => r.abort())
  await freshApp(page, '/study')

  await page.getByTestId('add-video').click()
  await page.getByTestId('video-url').fill('https://example.com/watch?v=dQw4w9WgXcQ')
  await expect(page.getByRole('alert')).toContainText('doesn’t look like a YouTube')
  await expect(page.getByTestId('save-video')).toBeDisabled()

  await page.getByTestId('video-url').fill('https://youtu.be/dQw4w9WgXcQ?si=xyz')
  await page.getByLabel('Title').fill('Deep focus session')
  await page.getByTestId('save-video').click()
  await page.getByTestId('add-video').click()
  await page.getByTestId('video-url').fill('https://www.youtube.com/shorts/aBcDeFgHiJk')
  await page.getByLabel('Title').fill('Short study clip')
  await page.getByTestId('save-video').click()
  await expect(page.getByTestId('video-card')).toHaveCount(2)
  const videos = await table<Video>(page, 'videos')
  expect(videos.map((v) => v.videoId).sort()).toEqual(['aBcDeFgHiJk', 'dQw4w9WgXcQ'])

  // Favourite
  await page.getByRole('button', { name: 'Favourite', exact: true }).first().click()
  await expect.poll(async () => (await table<Video>(page, 'videos')).filter((v) => v.favorite).length).toBe(1)

  // Playlist: create, add both, remove one
  await page.getByRole('button', { name: 'New playlist' }).click()
  await page.getByLabel('Name').fill('Exam week')
  await page.getByRole('button', { name: 'Save' }).click()
  for (const i of [0, 1]) {
    await page.getByRole('button', { name: 'Video options' }).nth(i).click()
    await page.getByRole('button', { name: 'Exam week' }).click()
    await page.keyboard.press('Escape')
  }
  await expect.poll(async () => (await table<Playlist>(page, 'playlists'))[0]?.videoIds.length).toBe(2)
  await page.getByRole('button', { name: 'Video options' }).nth(0).click()
  await page.getByRole('button', { name: 'Exam week' }).click()
  await page.keyboard.press('Escape')
  await expect.poll(async () => (await table<Playlist>(page, 'playlists'))[0]?.videoIds.length).toBe(1)

  // Playback attempt: YouTube unreachable → helpful message + direct link
  await page.getByRole('button', { name: /^Play Deep focus/ }).click()
  const player = page.getByLabel('Study With Me player')
  await expect(player.getByRole('alert')).toContainText(/reach YouTube|offline/)
  await expect(player.getByRole('link', { name: 'Open on YouTube' }).first()).toHaveAttribute('href', 'https://www.youtube.com/watch?v=dQw4w9WgXcQ')

  // Player persists across sections
  await page.getByRole('link', { name: 'Tasks' }).click()
  await expect(page.getByLabel('Study With Me player')).toBeVisible()
})
