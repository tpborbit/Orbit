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

  // Playlist: create with a video ticked, add another from the ••• menu, remove one in the dialog
  await page.getByRole('button', { name: 'New playlist' }).click()
  await page.getByLabel('Playlist name').fill('Exam week')
  await page.getByTestId('playlist-video').nth(0).click()
  await page.getByTestId('playlist-save').click()
  await expect.poll(async () => (await table<Playlist>(page, 'playlists'))[0]?.videoIds.length).toBe(1)
  await expect(page.getByText('1 videos · plays in order')).toBeVisible() // the new playlist opens
  await page.getByLabel('Playlist filter').selectOption('')
  // open the menu of the video that isn't in the playlist yet
  const inId = (await table<Playlist>(page, 'playlists'))[0].videoIds[0]
  const inTitle = (await table<Video & { id: string; title: string }>(page, 'videos')).find((v) => v.id === inId)!.title
  await page.getByTestId('video-card').filter({ hasNotText: inTitle }).getByRole('button', { name: 'Video options' }).click()
  await page.getByRole('button', { name: 'Exam week', exact: true }).click()
  await expect(page.getByText('Added to “Exam week”')).toBeVisible()
  await expect.poll(async () => (await table<Playlist>(page, 'playlists'))[0]?.videoIds.length).toBe(2)
  await page.getByLabel('Playlist filter').selectOption({ index: 1 })
  await page.getByTestId('playlist-add-videos').click()
  await page.getByTestId('playlist-video').nth(0).click()
  await page.getByTestId('playlist-save').click()
  await expect.poll(async () => (await table<Playlist>(page, 'playlists'))[0]?.videoIds.length).toBe(1)
  await page.getByLabel('Playlist filter').selectOption('')

  // Playback attempt: YouTube unreachable → helpful message + direct link
  await page.getByRole('button', { name: /^Play Deep focus/ }).click()
  const player = page.getByLabel('Study With Me player')
  await expect(player.getByRole('alert')).toContainText(/reach YouTube|offline/)
  await expect(player.getByRole('link', { name: 'Open on YouTube' }).first()).toHaveAttribute('href', 'https://www.youtube.com/watch?v=dQw4w9WgXcQ')

  // Player persists across sections
  await page.getByRole('link', { name: 'Tasks' }).click()
  await expect(page.getByLabel('Study With Me player')).toBeVisible()
})
