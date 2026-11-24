import { expect, test } from '@playwright/test'

/* public/yt-embed.html: the YouTube player page the iPad / Android apps load from Orbit's website
 * (YouTube refuses the apps' own capacitor:// address with error 153). */
test('app video page reports a bad link to the app instead of hanging', async ({ page }) => {
  await page.goto('/')
  const msg = await page.evaluate(
    () =>
      new Promise((resolve) => {
        window.addEventListener('message', (e) => (e.data as { source?: string })?.source === 'orbit-yt' && resolve(e.data))
        const f = document.createElement('iframe')
        f.src = '/yt-embed.html?v=bad'
        document.body.appendChild(f)
      }),
  )
  expect(msg).toEqual({ source: 'orbit-yt', type: 'error', data: 2 })
})
