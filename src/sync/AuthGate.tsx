/* Orbit requires an account: nothing opens until someone is signed in.
 * - A device that was signed in still opens offline (the sign-in can't be refreshed without internet).
 * - Opening a password-reset link shows "Set a new password".
 * - A different account on a device holding someone else's notebooks chooses before seeing anything.
 * Note: this is a web app running on the user's device — the gate stops normal use; the data itself
 * is protected by the database (each account can only read its own records and files). */
import { useEffect, useState, type ReactNode } from 'react'
import { LogOut } from 'lucide-react'
import { GlassButton, GlassPanel } from '../components/glass'
import { cloudConfigured } from './backend'
import { lastSignedInUser, startSync, useSync } from './engine'
import { setNewPassword, signOut, useRecovery } from './auth'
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

export function AuthGate({ children }: { children: ReactNode }) {
  const s = useSync()
  const recovery = useRecovery((r) => r.active)
  const online = useOnline()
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
  if (!online && lastSignedInUser()) return <>{children}</>
  rememberApproveLink() // admin opened a request link while signed out: continue there after sign-in
  return (
    <Screen>
      {!online && <p className="px-5 pt-4 text-[13px] text-[var(--danger)]">You’re offline. Connect to the internet to sign in.</p>}
      <SignInForm bare />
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
