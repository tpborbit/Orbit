import { expect, test, type Page } from '@playwright/test'

/* Real Supabase client (no fake backend): the saved sign-in must open Orbit without internet. */
const KEY = 'sb-xxpwplhjtanrtpxlfsnd-auth-token'

async function setup(page: Page, opts: { savedSignIn: boolean }) {
  await page.addInitScript(() => ((window as unknown as Record<string, unknown>).__orbitFirstRunDefaults = { cute: false, pets: [] }))
  await page.goto('/#/settings')
  await page.evaluate(
    ([key, saved]) =>
      new Promise<void>((res) => {
        localStorage.clear()
        if (saved) {
          const past = Math.floor(Date.now() / 1000) - 3600 // the access token expired an hour ago
          localStorage.setItem(
            key as string,
            JSON.stringify({ access_token: 'expired', refresh_token: 'r1', token_type: 'bearer', expires_in: 3600, expires_at: past, user: { id: 'u-1', email: 'me@orbit.app', aud: 'authenticated' } }),
          )
        }
        const r = indexedDB.deleteDatabase('orbit')
        r.onsuccess = r.onerror = r.onblocked = () => res()
      }),
    [KEY, opts.savedSignIn] as const,
  )
}

test('no internet (requests fail): signed-in device opens straight into Orbit', async ({ page }) => {
  await setup(page, { savedSignIn: true })
  await page.route('**/*.supabase.co/**', (r) => r.abort('internetdisconnected'))
  await page.reload()
  await expect(page.getByRole('link', { name: 'Tasks' }).first()).toBeVisible({ timeout: 4000 })
  await expect(page.getByTestId('auth-gate')).toHaveCount(0)
  // still there a while later (no late lock-out)
  await page.waitForTimeout(2000)
  await expect(page.getByTestId('auth-gate')).toHaveCount(0)
})

test('Wi-Fi without internet (requests hang): still opens straight away', async ({ page }) => {
  await setup(page, { savedSignIn: true })
  await page.route('**/*.supabase.co/**', () => {
    /* never answers */
  })
  await page.reload()
  await expect(page.getByRole('link', { name: 'Tasks' }).first()).toBeVisible({ timeout: 4000 })
  await page.waitForTimeout(9000) // past the 8 s check timeout
  await expect(page.getByTestId('auth-gate')).toHaveCount(0)
})

test('never signed in on this device + no internet: the sign-in screen shows (not a blank page)', async ({ page }) => {
  await setup(page, { savedSignIn: false })
  await page.route('**/*.supabase.co/**', () => {})
  await page.reload()
  await expect(page.getByTestId('sign-in')).toBeVisible({ timeout: 10000 })
})

test('online and the server says the sign-in is no longer valid: back to the sign-in screen', async ({ page }) => {
  await setup(page, { savedSignIn: true })
  await page.route('**/*.supabase.co/**', (r) => r.fulfill({ status: 400, contentType: 'application/json', body: JSON.stringify({ error: 'invalid_grant', error_description: 'Invalid Refresh Token: Refresh Token Not Found', code: 'refresh_token_not_found' }) }))
  await page.reload()
  await expect(page.getByTestId('sign-in')).toBeVisible({ timeout: 10000 })
})
