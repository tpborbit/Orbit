/* Orbit requires an account: nothing opens until someone is signed in.
 * - A device that was signed in still opens offline (the sign-in can't be refreshed without internet).
 * - Opening a password-reset link shows "Set a new password".
 * - A different account on a device holding someone else's notebooks chooses before seeing anything.
 * Note: this is a web app running on the user's device — the gate stops normal use; the data itself
 * is protected by the database (each account can only read its own records and files). */
import { isNativeApp } from '../native'
import { setNoAccount, useNoAccount } from './noAccount'
import { useEffect, useState, type ReactNode } from 'react'
import { LogOut } from 'lucide-react'
import { GlassButton, GlassPanel } from '../components/glass'
import { cloudConfigured, enabledProviders } from './backend'
import { lastSignedInUser, startSync, useSync } from './engine'
import { sendMagicLink, sendPasswordReset, setNewPassword, signInWith, signInWithPassword, signOut, signUp, useRecovery } from './auth'
import { nativeGate, onGateAction, setGate, type GateKind } from '../features/nativeShell/nativeGate'
import { toast } from '../components/glass/toast'
import { AccountChoice, SignInForm } from './AccountSection'
import { ResumeApproveLink, WaitingForApproval, rememberApproveLink } from './Access'

function useOnline() {
  const [on, setOn] = useState(navigator.onLine)
  useEffect(() => {
    const up = () => {
      setOn(true)
      void startSync() // refresh the sign-in once back online
    }
    const down = () => setOn(false)
    window.addEventListener('online', up)
    window.addEventListener('offline', down)
    return () => {
      window.removeEventListener('online', up)
      window.removeEventListener('offline', down)
    }
  }, [])
  return on
}

/** which screen: the app itself, or one of the sign-in screens */
function gateKind(s: ReturnType<typeof useSync.getState>, recovery: boolean, online: boolean, noAccount: boolean): GateKind | 'app' {
  if (!cloudConfigured || (window as unknown as { __orbitSelfTest?: boolean }).__orbitSelfTest) return 'app'
  if (recovery) return 'recovery'
  if (!s.authChecked) return 'boot'
  if (s.user) {
    if (s.access && s.access !== 'approved') return s.access === 'denied' ? 'denied' : 'waiting'
    if (s.state === 'choose') return 'choose'
    return 'app'
  }
  if (!online && lastSignedInUser()) return 'app'
  if (noAccount) return 'app'
  return 'signin'
}

/**
 * iPad: these screens are native (ShellGate.swift). This says which one to show and does what its buttons ask.
 */
function useNativeGate(kind: GateKind | 'app', email: string | undefined, online: boolean) {
  const [msg, setMsg] = useState<{ ok: boolean; text: string } | null>(null)
  const [busy, setBusy] = useState(false)
  const [providers, setProviders] = useState<string[]>([])
  useEffect(() => {
    if (!nativeGate || kind !== 'signin') return
    let live = true
    void enabledProviders().then((p) => live && setProviders(p))
    return () => {
      live = false
    }
  }, [kind])
  // a new screen starts without the last one's message
  useEffect(() => setMsg(null), [kind])
  useEffect(() => {
    if (!nativeGate || kind === 'app') return
    setGate({ kind, email, online, providers, msg, busy, canSkip: true })
  }, [kind, email, online, providers, msg, busy])
  // waiting for approval: check again when you come back to Orbit, and every 30 s
  useEffect(() => {
    if (!nativeGate || kind !== 'waiting') return
    const onVis = () => document.visibilityState === 'visible' && void startSync()
    document.addEventListener('visibilitychange', onVis)
    const id = window.setInterval(onVis, 30_000)
    return () => {
      document.removeEventListener('visibilitychange', onVis)
      window.clearInterval(id)
    }
  }, [kind])
  useEffect(
    () =>
      onGateAction(async (a) => {
        const email = (a.email ?? '').trim()
        const pw = a.password ?? ''
        setBusy(true)
        setMsg(null)
        try {
          switch (a.action) {
            case 'signin':
              await signInWithPassword(email, pw)
              break
            case 'signup': {
              const needsConfirm = await signUp(email, pw)
              if (needsConfirm) setMsg({ ok: true, text: `Almost done — confirm your email from the message we sent to ${email}, then sign in. Orbit is invite-only: you can start once the admin approves your account.` })
              else toast('Account created — syncing now.', 'success')
              break
            }
            case 'link':
              await sendMagicLink(email)
              setMsg({ ok: true, text: `We sent a sign-in link to ${email}. Open it on this iPad.` })
              break
            case 'reset':
              await sendPasswordReset(email)
              setMsg({ ok: true, text: `Password reset link sent to ${email}.` })
              break
            case 'apple':
            case 'google':
              await signInWith(a.action)
              break
            case 'newPassword':
              await setNewPassword(pw)
              break
            case 'noAccount':
              setNoAccount(true)
              break
            case 'check':
              await startSync()
              break
            case 'signOut':
              await signOut()
              break
            case 'upload':
            case 'fresh':
              await startSync(a.action)
              break
            case 'reload':
              location.reload()
              break
          }
        } catch (e) {
          setMsg({ ok: false, text: (e as Error).message })
        } finally {
          setBusy(false)
        }
      }),
    [],
  )
}

export function AuthGate({ children }: { children: ReactNode }) {
  const s = useSync()
  const recovery = useRecovery((r) => r.active)
  const online = useOnline()
  const noAccount = useNoAccount((x) => x.on) && isNativeApp
  const kind = gateKind(s, recovery, online, noAccount)
  useNativeGate(kind, s.user?.email ?? undefined, online)
  // iPad: the native screens are over this (nothing of the web's shows through)
  if (nativeGate && kind !== 'app') {
    if (kind === 'signin') rememberApproveLink()
    return null
  }
  if (!cloudConfigured || (window as unknown as { __orbitSelfTest?: boolean }).__orbitSelfTest) return <>{children}</>
  if (recovery)
    return (
      <Screen>
        <NewPassword />
      </Screen>
    )
  if (!s.authChecked) return <Screen>{null}</Screen>
  if (s.user) {
    if (s.access && s.access !== 'approved')
      return (
        <Screen>
          <WaitingForApproval status={s.access} />
        </Screen>
      )
    if (s.state === 'choose')
      return (
        <Screen>
          <div className="flex flex-col gap-3 p-5">
            <div className="text-[17px] font-semibold">Welcome, {s.user.email}</div>
            <AccountChoice />
            <GlassButton size="sm" variant="ghost" className="self-start" icon={<LogOut size={15} />} onClick={() => void signOut()}>
              Use a different account
            </GlassButton>
          </div>
        </Screen>
      )
    return (
      <>
        <ResumeApproveLink />
        {children}
      </>
    )
  }
  // offline: let the person who was signed in here keep working
  if ((!online && lastSignedInUser()) || noAccount) return <>{children}</>
  rememberApproveLink() // admin opened a request link while signed out: continue there after sign-in
  return (
    <Screen>
      {!online && <p className="px-5 pt-4 text-[13px] text-[var(--danger)]">You’re offline. Connect to the internet to sign in.</p>}
      <SignInForm bare />
      {isNativeApp && (
        <div className="flex flex-col gap-1 border-t border-[var(--separator)] p-5">
          <GlassButton variant="ghost" onClick={() => setNoAccount(true)}>
            Use Orbit without an account
          </GlassButton>
          <p className="text-center text-[12px] text-[var(--text-2)]">Everything stays on this device. You can sign in later.</p>
        </div>
      )}
    </Screen>
  )
}

function Screen({ children }: { children: ReactNode }) {
  return (
    <div className="relative flex min-h-dvh items-center justify-center overflow-y-auto p-4" data-testid="auth-gate">
      <div className="app-backdrop" aria-hidden />
      <div className="w-full max-w-[460px]">
        <div className="mb-5 flex flex-col items-center gap-2 text-center">
          <img src="./icon-192.png" alt="" className="h-16 w-16 rounded-[18px] shadow-lg" />
          <h1 className="text-[26px] font-bold tracking-tight">Orbit</h1>
          <p className="text-[14px] text-[var(--text-2)]">Your notebooks, planner and tasks — on every device.</p>
        </div>
        {children && <GlassPanel>{children}</GlassPanel>}
      </div>
    </div>
  )
}

function NewPassword() {
  const [pw, setPw] = useState('')
  const [err, setErr] = useState<string | null>(null)
  const [busy, setBusy] = useState(false)
  return (
    <form
      className="flex flex-col gap-3 p-5"
      onSubmit={async (e) => {
        e.preventDefault()
        if (pw.length < 8) return setErr('Use at least 8 characters.')
        setBusy(true)
        try {
          await setNewPassword(pw)
        } catch (x) {
          setErr((x as Error).message)
        } finally {
          setBusy(false)
        }
      }}
    >
      <div className="text-[16px] font-semibold">Set a new password</div>
      <input className="field" type="password" autoComplete="new-password" placeholder="New password (8+ characters)" aria-label="New password" value={pw} onChange={(e) => setPw(e.target.value)} />
      {err && (
        <p className="text-[13px] text-[var(--danger)]" role="alert">
          {err}
        </p>
      )}
      <GlassButton type="submit" variant="primary" disabled={busy}>
        {busy ? 'Saving…' : 'Save password'}
      </GlassButton>
    </form>
  )
}
