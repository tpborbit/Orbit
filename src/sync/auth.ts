/* Sign-in for cloud sync (Supabase Auth). */
import { create } from 'zustand'
import { supabase } from './backend'
import { deleteAccount, startSync, stopSync } from './engine'
import { setNoAccount } from './noAccount'
import { APP_SCHEME, AUTH_CALLBACK, OrbitNative, closeInAppBrowser, isIosApp, isNativeApp, openInAppBrowser } from '../native'

/** true after opening a password-reset link: show "set a new password" */
export const useRecovery = create<{ active: boolean }>(() => ({ active: false }))

export async function setNewPassword(password: string) {
  const { error } = await sb().auth.updateUser({ password })
  if (error) throw new Error(friendly(error.message))
  useRecovery.setState({ active: false })
}

// the iPad app gets links back through its own URL scheme (allow it in Supabase → Auth → URL Configuration)
const redirect = () => (isNativeApp ? AUTH_CALLBACK : `${location.origin}${location.pathname}`)

function sb() {
  const c = supabase()
  if (!c) throw new Error('Cloud sync isn’t set up for this version of Samut yet.')
  return c
}

const friendly = (m: string) =>
  /invalid login/i.test(m)
    ? 'Wrong email or password.'
    : /not confirmed/i.test(m)
      ? 'Please confirm your email first — check your inbox for the link.'
      : /code verifier|flow state/i.test(m)
        ? 'That sign-in link is no longer good. Please sign in again here.'
      : /rate limit/i.test(m)
        ? 'Too many emails were sent just now. Please wait a few minutes and try again.'
        : /already registered/i.test(m)
          ? 'That email already has an account — sign in instead.'
          : m

export async function signInWithPassword(email: string, password: string) {
  const { error } = await sb().auth.signInWithPassword({ email: email.trim(), password })
  if (error) throw new Error(friendly(error.message))
}

/** returns true when the account still needs its email confirmed */
export async function signUp(email: string, password: string): Promise<boolean> {
  const { data, error } = await sb().auth.signUp({ email: email.trim(), password, options: { emailRedirectTo: redirect() } })
  if (error) throw new Error(friendly(error.message))
  return !data.session
}

export async function sendMagicLink(email: string) {
  const { error } = await sb().auth.signInWithOtp({ email: email.trim(), options: { emailRedirectTo: redirect() } })
  if (error) throw new Error(friendly(error.message))
}

/** closing the sign-in window isn't an error: nothing to say */
async function native<T>(run: () => Promise<T>): Promise<T | null> {
  try {
    return await run()
  } catch (e) {
    if (/cancelled/i.test((e as Error).message)) return null
    throw e
  }
}

export async function signInWith(provider: 'google' | 'apple') {
  if (isIosApp && provider === 'apple') {
    const a = await native(() => OrbitNative.appleSignIn())
    if (!a) return
    const { error } = await sb().auth.signInWithIdToken({ provider: 'apple', token: a.token, nonce: a.nonce })
    if (error) throw new Error(friendly(error.message))
    // (Apple tells the name only the first time)
    if (a.name) void sb().auth.updateUser({ data: { full_name: a.name } }).catch(() => {})
    return
  }
  if (isIosApp) {
    const { data, error } = await sb().auth.signInWithOAuth({ provider, options: { redirectTo: redirect(), skipBrowserRedirect: true } })
    if (error) throw new Error(friendly(error.message))
    const back = data.url ? await native(() => OrbitNative.webSignIn({ url: data.url, scheme: APP_SCHEME })) : null
    if (back) await finishAuthRedirect(back.url)
    return
  }
  if (isNativeApp) {
    // Google doesn't allow sign-in inside an app's web view: use the in-app Safari sheet, which
    // comes back to Orbit through its URL scheme (finishAuthRedirect)
    const { data, error } = await sb().auth.signInWithOAuth({ provider, options: { redirectTo: redirect(), skipBrowserRedirect: true } })
    if (error) throw new Error(friendly(error.message))
    if (data.url) await openInAppBrowser(data.url)
    return
  }
  const { error } = await sb().auth.signInWithOAuth({ provider, options: { redirectTo: redirect() } })
  if (error) throw new Error(friendly(error.message))
}

/** iPad app: a sign-in / confirm / reset link came back (com.ponpaul.orbit://auth?code=…) */
export async function finishAuthRedirect(url: string) {
  await closeInAppBrowser()
  const u = new URL(url)
  const q = new URLSearchParams(u.search + '&' + u.hash.replace(/^#/, ''))
  const err = q.get('error_description')
  if (err) throw new Error(friendly(err))
  const code = q.get('code')
  if (!code) return
  // the iPad gives the last link again when Samut's pages start anew: each one counts once
  const USED = 'samut-auth-code'
  try {
    if (localStorage.getItem(USED) === code) return
    localStorage.setItem(USED, code)
  } catch {
    /* ignore */
  }
  const { error } = await sb().auth.exchangeCodeForSession(code)
  if (!error) return
  // (the connection, not the link: the same link may be tried again)
  if (/fetch|network|load failed|timed? ?out|connection/i.test(error.message)) {
    try {
      localStorage.removeItem(USED)
    } catch {
      /* ignore */
    }
  }
  // (an old link, and you're signed in already: nothing to say)
  if ((await sb().auth.getSession()).data.session) return
  throw new Error(friendly(error.message))
}

export async function sendPasswordReset(email: string) {
  const { error } = await sb().auth.resetPasswordForEmail(email.trim(), { redirectTo: redirect() })
  if (error) throw new Error(friendly(error.message))
}

/** Settings › Account › Delete my account: Orbit goes on without one */
export async function deleteMyAccount() {
  await deleteAccount()
  setNoAccount(true)
  // (the account is gone: only this device's sign-in is left to forget)
  await supabase()?.auth.signOut({ scope: 'local' })
}

export async function signOut() {
  stopSync()
  setNoAccount(false)
  await supabase()?.auth.signOut()
}

let watching = false
/** Start sync at launch and whenever the signed-in user changes. */
export function initCloud() {
  void startSync()
  const c = supabase()
  if (!c || watching) return
  watching = true
  c.auth.onAuthStateChange((event) => {
    if (event === 'SIGNED_IN') setNoAccount(false)
    if (event === 'PASSWORD_RECOVERY') useRecovery.setState({ active: true })
    if (event === 'SIGNED_IN' || event === 'SIGNED_OUT' || event === 'USER_UPDATED') setTimeout(() => void startSync(), 0)
  })
}
