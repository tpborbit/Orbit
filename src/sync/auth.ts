/* Sign-in for cloud sync (Supabase Auth). */
import { create } from 'zustand'
import { supabase } from './backend'
import { startSync, stopSync } from './engine'

/** true after opening a password-reset link: show "set a new password" */
export const useRecovery = create<{ active: boolean }>(() => ({ active: false }))

export async function setNewPassword(password: string) {
  const { error } = await sb().auth.updateUser({ password })
  if (error) throw new Error(friendly(error.message))
  useRecovery.setState({ active: false })
}

const redirect = () => `${location.origin}${location.pathname}`

function sb() {
  const c = supabase()
  if (!c) throw new Error('Cloud sync isn’t set up for this version of Orbit yet.')
  return c
}

const friendly = (m: string) =>
  /invalid login/i.test(m)
    ? 'Wrong email or password.'
    : /not confirmed/i.test(m)
      ? 'Please confirm your email first — check your inbox for the link.'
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

export async function signInWith(provider: 'google' | 'apple') {
  const { error } = await sb().auth.signInWithOAuth({ provider, options: { redirectTo: redirect() } })
  if (error) throw new Error(friendly(error.message))
}

export async function sendPasswordReset(email: string) {
  const { error } = await sb().auth.resetPasswordForEmail(email.trim(), { redirectTo: redirect() })
  if (error) throw new Error(friendly(error.message))
}

export async function signOut() {
  stopSync()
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
    if (event === 'PASSWORD_RECOVERY') useRecovery.setState({ active: true })
    if (event === 'SIGNED_IN' || event === 'SIGNED_OUT' || event === 'USER_UPDATED') setTimeout(() => void startSync(), 0)
  })
}
