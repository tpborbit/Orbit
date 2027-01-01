import { expect, test, type Page } from '@playwright/test'
import { navItem } from './helpers'

/** fake server with invite-only access; state lives in localStorage so it survives reloads */
async function setup(page: Page, who: { email: string; access: string; admin?: boolean }) {
  await page.addInitScript(() => {
    const ls = (k: string, d: string) => localStorage.getItem(k) ?? d
    const reqs = () => JSON.parse(ls('__reqs', '[]')) as { email: string; status: string; token: string; requested_at: string; decided_at: string | null }[]
    ;(window as unknown as Record<string, unknown>).__orbitSyncBackend = {
      user: async () => (ls('__out', '0') === '1' ? null : { id: ls('__email', 'x'), email: ls('__email', 'x') }),
      access: async () => ls('__access', 'pending'),
      isAdmin: async () => ls('__admin', '0') === '1',
      accessRequests: async () => (ls('__admin', '0') === '1' ? reqs() : null),
      reviewAccess: async (token: string, approve: boolean) => {
        if (ls('__admin', '0') !== '1') throw new Error('Only the Samut admin can do this. Sign in with the admin account.')
        const all = reqs()
        const r = all.find((x) => x.token === token)
        if (!r) throw new Error('This request no longer exists.')
        r.status = approve ? 'approved' : 'denied'
        localStorage.setItem('__reqs', JSON.stringify(all))
        return r.status
      },
      push: async () => {},
      pull: async () => [],
      uploadFile: async () => {},
      downloadFile: async () => {
        throw new Error('no')
      },
    }
  })
  await page.goto('/#/settings')
  await page.evaluate(
    (w) =>
      new Promise<void>((res) => {
        localStorage.clear()
        localStorage.setItem('__email', w.email)
        localStorage.setItem('__access', w.access)
        localStorage.setItem('__admin', w.admin ? '1' : '0')
        localStorage.setItem('__reqs', JSON.stringify([{ email: 'friend@x.com', status: 'pending', token: 'tok-1', requested_at: new Date().toISOString(), decided_at: null }]))
        const r = indexedDB.deleteDatabase('orbit')
        r.onsuccess = r.onerror = r.onblocked = () => res()
      }),
    who,
  )
}

test('a new account waits for approval and gets in once approved', async ({ page }) => {
  await setup(page, { email: 'friend@x.com', access: 'pending' })
  await page.goto('/#/tasks')
  await page.reload()
  await expect(page.getByTestId('access-pending')).toBeVisible()
  await expect(page.getByTestId('access-pending')).toContainText('friend@x.com')
  await expect(page.getByRole('navigation')).toHaveCount(0)
  expect(await page.evaluate(() => localStorage.getItem('orbit-last-user'))).toBeNull() // not remembered for offline use
  // admin approves → "Check again" lets them in
  await page.evaluate(() => localStorage.setItem('__access', 'approved'))
  await page.getByRole('button', { name: 'Check again' }).click()
  await expect(page.getByTestId('auth-gate')).toHaveCount(0)
  await expect(navItem(page, 'Tasks')).toBeVisible()
})

test('a declined account sees a message and can only sign out', async ({ page }) => {
  await setup(page, { email: 'friend@x.com', access: 'denied' })
  await page.reload()
  await expect(page.getByTestId('access-denied')).toBeVisible()
  await expect(page.getByRole('button', { name: 'Check again' })).toHaveCount(0)
  await expect(page.getByRole('button', { name: 'Sign out' })).toBeVisible()
})

test('admin: the email link opens the request; approve it; Settings lists everyone', async ({ page }) => {
  await setup(page, { email: 'admin@x.com', access: 'approved', admin: true })
  await page.goto('/#/approve?t=tok-1')
  await page.reload()
  await expect(page.getByTestId('approve-page')).toContainText('friend@x.com')
  await page.getByRole('button', { name: 'Approve' }).click()
  await expect(page.getByRole('status')).toContainText('Approved — friend@x.com can open Samut now.')
  await page.getByRole('button', { name: 'See everyone with access' }).click()
  const row = page.getByTestId('access-requests').getByTestId('access-row')
  await expect(row).toContainText('friend@x.com')
  await expect(row).toContainText('Approved')
  await row.getByRole('button', { name: 'Remove friend@x.com' }).click()
  await expect(row).toContainText('Declined')
})

test('non-admin: no requests list, and an approval link is refused', async ({ page }) => {
  await setup(page, { email: 'someone@x.com', access: 'approved' })
  await page.goto('/#/settings')
  await page.reload()
  await expect(page.getByRole('heading', { name: 'Settings' })).toBeVisible()
  await expect(page.getByTestId('access-requests')).toHaveCount(0)
  await page.goto('/#/approve?t=tok-1')
  await expect(page.getByTestId('approve-page')).toContainText('Only the Samut admin')
})

test('sign-up explains it is invite-only', async ({ page }) => {
  await page.addInitScript(() => {
    ;(window as unknown as Record<string, unknown>).__orbitSyncBackend = { user: async () => null, push: async () => {}, pull: async () => [], uploadFile: async () => {}, downloadFile: async () => new Blob() }
  })
  await page.goto('/')
  await page.getByRole('radio', { name: 'Create account' }).click()
  await expect(page.getByTestId('invite-note')).toContainText('invite-only')
})

test('admin signed out: opening the email link, then signing in (e.g. Google), continues to the request', async ({ page }) => {
  await setup(page, { email: 'admin@x.com', access: 'approved', admin: true })
  await page.evaluate(() => localStorage.setItem('__out', '1'))
  await page.goto('/#/approve?t=tok-1')
  await page.reload()
  await expect(page.getByTestId('sign-in')).toBeVisible()
  // sign-in returns to the app's start page (the #/approve part is lost on the way)
  await page.evaluate(() => localStorage.setItem('__out', '0'))
  await page.goto('/#/')
  await page.reload()
  await expect(page.getByTestId('approve-page')).toContainText('friend@x.com')
  // only once: going elsewhere afterwards works normally
  await page.getByRole('button', { name: 'See everyone with access' }).click()
  await expect(page.getByTestId('access-requests')).toBeVisible()
})
