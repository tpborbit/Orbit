import { expect, test } from '@playwright/test'
import { freshApp } from './helpers'

test('signed out: only the sign-in screen is reachable', async ({ page }) => {
  await freshApp(page, '/', { signedIn: false })
  await expect(page.getByTestId('auth-gate')).toBeVisible()
  await expect(page.getByTestId('sign-in')).toBeVisible()
  await expect(page.getByRole('navigation')).toHaveCount(0) // no sidebar, no app
  for (const path of ['/documents', '/tasks', '/settings', '/workspace']) {
    await page.goto('/#' + path)
    await expect(page.getByTestId('auth-gate')).toBeVisible()
    await expect(page.getByRole('heading', { name: 'Notebooks & Docs' })).toHaveCount(0)
  }
  // the screen is interactive (a real tap, not just visible)
  await page.getByRole('radio', { name: 'Create account' }).click()
  const byEmail = page.getByRole('button', { name: 'Create an account with email' })
  if (await byEmail.isVisible()) await byEmail.click()
  await expect(page.getByPlaceholder('Choose a password (8+ characters)')).toBeVisible()
  // the form checks input before contacting the server
  await page.getByLabel('Email', { exact: true }).fill('not-an-email')
  await page.getByTestId('sign-in-submit').click()
  await expect(page.getByTestId('sign-in-message')).toHaveText('Enter a valid email address.')
})

test('signed in: the app opens; offline with a remembered sign-in it still opens', async ({ page, context }) => {
  await freshApp(page, '/')
  await expect(page.getByTestId('auth-gate')).toHaveCount(0)
  await expect(page.getByRole('link', { name: 'Tasks' }).first()).toBeVisible()
  // remembered on this device
  expect(await page.evaluate(() => localStorage.getItem('orbit-last-user'))).toContain('tester@orbit.app')
  // offline + sign-in can't be confirmed → still opens for the person who was signed in here
  await page.evaluate(() => {
    ;(window as unknown as { __orbitSyncBackend: { user: () => Promise<unknown> } }).__orbitSyncBackend.user = async () => null
  })
  await context.setOffline(true)
  await page.evaluate(() => window.dispatchEvent(new Event('offline')))
  await expect(page.getByRole('link', { name: 'Tasks' }).first()).toBeVisible()
  await context.setOffline(false)
})

test('"Continue with Google / Apple" only for providers switched on in Supabase', async ({ page }) => {
  let external: Record<string, boolean> = { email: true }
  await page.route('**/auth/v1/settings', (r) => r.fulfill({ json: { external } }))
  await freshApp(page, '/', { signedIn: false })
  await expect(page.getByTestId('sign-in')).toBeVisible()
  await expect(page.getByLabel('Email', { exact: true })).toBeVisible()
  // only email is on (Orbit's project today): no buttons that would open an error page
  await expect(page.getByRole('button', { name: /Continue with/ })).toHaveCount(0)
  await expect(page.getByText('or with email')).toHaveCount(0)

  external = { email: true, google: true }
  await page.reload()
  await expect(page.getByRole('button', { name: 'Continue with Google' })).toBeVisible()
  await expect(page.getByRole('button', { name: 'Continue with Apple' })).toHaveCount(0)
})
