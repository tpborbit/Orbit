import { expect, test } from '@playwright/test'
import { freshApp, table, navItem } from './helpers'

type Video = { id: string; videoId: string; favorite: boolean }
type Playlist = { name: string; videoIds: string[] }

test('study with me: add, reject invalid, favourite, playlist, playback fallback', async ({ page }) => {
  // No network to YouTube in tests: block it so we exercise the failure path deterministically.
  await page.route(/youtube\.com|ytimg\.com|youtube-nocookie\.com/, (r) => r.abort())
  await freshApp(page, '/study')

  // adding is one line, the link (as on the iPad); the name can be changed from the video's menu
  const addVideo = async (link: string) => {
    await page.getByTestId('add-video').click()
    await page.getByTestId('ask-field').fill(link)
    await page.getByTestId('ask-ok').click()
  }
  const more = (title: string) => page.getByTestId('video-card').filter({ hasText: title }).getByRole('button', { name: 'Add to playlist or more' })
  const rename = async (from: string, to: string) => {
    await more(from).first().click()
    await page.getByRole('menuitem', { name: 'Rename…' }).click()
    await page.getByTestId('ask-field').fill(to)
    await page.getByTestId('ask-ok').click()
  }
  await addVideo('https://example.com/watch?v=dQw4w9WgXcQ')
  await expect(page.getByText('That isn’t a YouTube link.')).toBeVisible()
  expect(await table(page, 'videos')).toHaveLength(0)

  await addVideo('https://youtu.be/dQw4w9WgXcQ?si=xyz')
  await expect(page.getByTestId('video-card')).toHaveCount(1)
  await rename('Untitled video', 'Deep focus session')
  await addVideo('https://www.youtube.com/shorts/aBcDeFgHiJk')
  await expect(page.getByTestId('video-card')).toHaveCount(2)
  await rename('Untitled video', 'Short study clip')
  const videos = await table<Video>(page, 'videos')
  expect(videos.map((v) => v.videoId).sort()).toEqual(['aBcDeFgHiJk', 'dQw4w9WgXcQ'])

  // Favourite
  await page.getByRole('button', { name: 'Add to favourites' }).first().click()
  await expect.poll(async () => (await table<Video>(page, 'videos')).filter((v) => v.favorite).length).toBe(1)

  // Playlist: create, add a video from the library, add another from its menu, remove one
  const inPlaylist = async () => (await table<Playlist>(page, 'playlists'))[0]?.videoIds.length
  await page.getByTestId('new-playlist').click()
  await page.getByTestId('ask-field').fill('Exam week')
  await page.getByTestId('ask-ok').click()
  const side = page.getByRole('complementary', { name: 'Library' })
  await side.getByRole('button', { name: /^Exam week/ }).click({ button: 'right' })
  await page.getByRole('menuitem', { name: 'Add videos from your library…' }).click()
  await page.getByRole('button', { name: 'Select Deep focus session' }).click()
  await page.getByRole('button', { name: 'Add to “Exam week”' }).click()
  await expect.poll(inPlaylist).toBe(1)
  await side.getByRole('button', { name: /^All videos/ }).click()
  await more('Short study clip').click()
  await page.getByRole('menuitem', { name: 'Add to playlist' }).click()
  await page.getByRole('menuitem', { name: 'Exam week' }).click()
  await expect.poll(inPlaylist).toBe(2)
  await side.getByRole('button', { name: /^Exam week/ }).click()
  await more('Short study clip').click()
  await page.getByRole('menuitem', { name: 'Remove from this playlist' }).click()
  await expect.poll(inPlaylist).toBe(1)
  await side.getByRole('button', { name: /^All videos/ }).click()

  // Playback attempt: YouTube unreachable → helpful message + direct link
  await page.getByRole('button', { name: 'Play Deep focus session' }).click()
  const player = page.getByLabel('Study With Me player')
  await expect(player.getByRole('alert')).toContainText(/reach YouTube|offline/)
  await expect(player.getByRole('link', { name: 'Open on YouTube' }).first()).toHaveAttribute('href', 'https://www.youtube.com/watch?v=dQw4w9WgXcQ')

  // Player persists across sections
  await navItem(page, 'Tasks').click()
  await expect(page.getByLabel('Study With Me player')).toBeVisible()
})
