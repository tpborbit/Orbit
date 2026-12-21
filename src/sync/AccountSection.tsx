/* Settings → Account & sync */
import { useEffect, useState } from 'react'
import { Cloud, CloudOff, LogOut, RefreshCw } from 'lucide-react'
import { formatDistanceToNow } from 'date-fns'
import { GlassButton, GlassPanel, GlassSegmentedControl, confirmDialog, toast } from '../components/glass'
import { GlassSwitch } from '../components/glass/Switch'
import { backgroundSyncPreferred, isAndroidApp, isNativeApp, keepSyncingInBackground, setBackgroundSyncPreferred } from '../native'
import { cloudConfigured, enabledProviders, type OAuthProvider } from './backend'
import { sendMagicLink, sendPasswordReset, signInWith, signInWithPassword, signOut, signUp } from './auth'
import { BEFORE_SWITCH_KEY, keptBeforeSwitch, startSync, syncNow, useSync } from './engine'
import { db } from '../db/db'

export function AccountSection() {
  const s = useSync()
  if (!cloudConfigured)
    return (
      <GlassPanel>
        <div className="flex items-start gap-3 p-4 text-[14px]" data-testid="sync-unavailable">
          <CloudOff size={20} className="mt-0.5 shrink-0 text-[var(--text-3)]" />
          <div>
            <div className="font-medium">Cloud sync isn’t switched on yet</div>
            <div className="text-[12px] text-[var(--text-2)]">Everything is saved on this device. Sign-in and sync across your devices will appear here once it’s enabled.</div>
          </div>
        </div>
      </GlassPanel>
    )
  if (s.user) return <SignedIn />
  return <SignInForm />
}

function SignedIn() {
  const s = useSync()
  const label =
    s.state === 'syncing'
      ? 'Syncing…'
      : s.state === 'offline'
        ? 'Offline — changes will sync when you’re back online'
        : s.state === 'error'
          ? `Couldn’t sync: ${s.error}`
          : s.state === 'choose'
            ? 'Choose what to do with this device’s notebooks'
            : s.lastSync
              ? `Up to date · synced ${formatDistanceToNow(s.lastSync, { addSuffix: true })}`
              : 'Ready'
  return (
    <GlassPanel>
      <div className="flex flex-col gap-3 p-4" data-testid="account-signed-in">
        <div className="flex items-center gap-3">
          <span className="flex h-10 w-10 items-center justify-center rounded-full bg-[var(--accent-soft)] text-[var(--accent-text)]">
            <Cloud size={20} />
          </span>
          <div className="min-w-0 flex-1">
            <div className="truncate text-[15px] font-semibold" data-testid="account-email">
              {s.user?.email ?? 'Signed in'}
            </div>
            <div className={`text-[12px] ${s.state === 'error' ? 'text-[var(--danger)]' : 'text-[var(--text-2)]'}`} data-testid="sync-status">
              {label}
              {s.pending > 0 && s.state !== 'syncing' ? ` · ${s.pending} change${s.pending === 1 ? '' : 's'} waiting` : ''}
            </div>
          </div>
          <GlassButton size="sm" variant="glass" icon={<RefreshCw size={15} className={s.state === 'syncing' ? 'animate-spin' : ''} />} disabled={s.state === 'syncing' || s.state === 'choose'} onClick={() => void syncNow()} data-testid="sync-now">
            Sync now
          </GlassButton>
        </div>
        {s.notice && (
          <p className="rounded-[12px] bg-[var(--hover)] px-3 py-2 text-[12px] text-[var(--text-2)]" data-testid="sync-notice">
            {s.notice}
          </p>
        )}
        {s.state === 'choose' && <AccountChoice />}
        {s.state !== 'choose' && <KeptBeforeSwitch />}
        {isNativeApp && !s.notice && s.state === 'idle' && (
          <p className="text-[12px] text-[var(--text-2)]" data-testid="offline-ready">
            Everything is saved on this device too — notebooks, PDFs and pictures open without internet.
          </p>
        )}
        {isAndroidApp && <BackgroundSyncRow />}
        <p className="text-[12px] text-[var(--text-3)]">Your notebooks, PDFs, ink, tasks and settings sync across every device signed in to this account. Orbit keeps working offline.</p>
        <div>
          <GlassButton
            size="sm"
            variant="ghost"
            icon={<LogOut size={15} />}
            onClick={async () => {
              if (await confirmDialog({ title: 'Sign out?', body: 'Your notebooks stay on this device. Changes made while signed out sync the next time you sign in to this account.', confirmLabel: 'Sign out' })) await signOut()
            }}
            data-testid="sign-out"
          >
            Sign out
          </GlassButton>
        </div>
      </div>
    </GlassPanel>
  )
}

/** Android app: keep syncing while Orbit is off screen (shows an "Orbit is syncing" notification) */
function BackgroundSyncRow() {
  const [on, setOn] = useState(backgroundSyncPreferred)
  return (
    <div className="flex items-center gap-3" data-testid="background-sync">
      <div className="min-w-0 flex-1">
        <div className="text-[14px] font-medium">Keep syncing in the background</div>
        <div className="text-[12px] text-[var(--text-2)]">Shows an “Orbit is syncing” notification while Orbit is closed. Android limits this to about 6 hours a day. Changes always upload when you leave Orbit.</div>
      </div>
      <GlassSwitch
        label="Keep syncing in the background"
        checked={on}
        onChange={(v) => {
          setOn(v)
          setBackgroundSyncPreferred(v)
          keepSyncingInBackground(v)
        }}
      />
    </div>
  )
}

export function SignInForm({ bare }: { bare?: boolean }) {
  const [mode, setMode] = useState<'signin' | 'signup' | 'link'>('signin')
  const [email, setEmail] = useState('')
  const [password, setPassword] = useState('')
  const [busy, setBusy] = useState(false)
  const [msg, setMsg] = useState<{ ok: boolean; text: string } | null>(null)
  const [oauth, setOauth] = useState<OAuthProvider[]>([])
  useEffect(() => {
    let live = true
    void enabledProviders().then((p) => live && setOauth(p))
    return () => {
      live = false
    }
  }, [])
  const run = async (fn: () => Promise<void>) => {
    setBusy(true)
    setMsg(null)
    try {
      await fn()
    } catch (e) {
      setMsg({ ok: false, text: (e as Error).message })
    } finally {
      setBusy(false)
    }
  }
  const validEmail = /^\S+@\S+\.\S+$/.test(email.trim())
  const Wrap = bare ? 'div' : GlassPanel
  return (
    <Wrap>
      <form
        className="flex flex-col gap-3 p-4"
        noValidate
        data-testid="sign-in"
        onSubmit={(e) => {
          e.preventDefault()
          if (!validEmail) return setMsg({ ok: false, text: 'Enter a valid email address.' })
          if (mode === 'link')
            return void run(async () => {
              await sendMagicLink(email)
              setMsg({ ok: true, text: `We sent a sign-in link to ${email.trim()}. Open it on this device.` })
            })
          if (password.length < 8) return setMsg({ ok: false, text: 'Use at least 8 characters for the password.' })
          void run(async () => {
            if (mode === 'signin') await signInWithPassword(email, password)
            else {
              const needsConfirm = await signUp(email, password)
              if (needsConfirm) setMsg({ ok: true, text: `Almost done — confirm your email from the message we sent to ${email.trim()}, then sign in. Orbit is invite-only: you can start once the admin approves your account.` })
              else toast('Account created — syncing now.', 'success')
            }
          })
        }}
      >
        <div>
          <div className="text-[15px] font-semibold">{bare ? 'Sign in to Orbit' : 'Sign in to sync'}</div>
          <div className="text-[12px] text-[var(--text-2)]">{bare ? 'Use your account, or create one — it keeps your notebooks on all your devices.' : 'Keep your notebooks on all your devices. Everything stays on this device too and works offline.'}</div>
        </div>
        {oauth.length > 0 && (
          <>
            <div className={`grid grid-cols-1 gap-2 ${oauth.length > 1 ? 'sm:grid-cols-2' : ''}`}>
              {oauth.includes('apple') && (
                <GlassButton type="button" variant="glass" disabled={busy} onClick={() => void run(() => signInWith('apple'))} icon={<AppleMark />}>
                  Continue with Apple
                </GlassButton>
              )}
              {oauth.includes('google') && (
                <GlassButton type="button" variant="glass" disabled={busy} onClick={() => void run(() => signInWith('google'))} icon={<GoogleMark />}>
                  Continue with Google
                </GlassButton>
              )}
            </div>
            <div className="flex items-center gap-2 text-[11px] text-[var(--text-3)] uppercase">
              <span className="h-px flex-1 bg-[var(--separator)]" />
              or with email
              <span className="h-px flex-1 bg-[var(--separator)]" />
            </div>
          </>
        )}
        <GlassSegmentedControl
          size="sm"
          label="Email sign-in"
          value={mode}
          onChange={(m) => (setMode(m), setMsg(null))}
          options={[
            { value: 'signin', label: 'Sign in' },
            { value: 'signup', label: 'Create account' },
            { value: 'link', label: 'Email me a link' },
          ]}
        />
        {mode === 'signup' && (
          <p className="text-[12px] text-[var(--text-2)]" data-testid="invite-note">
            Orbit is invite-only. After you create an account, the admin gets a request and you can start once it’s approved.
          </p>
        )}
        <input className="field" type="email" autoComplete="email" placeholder="you@example.com" aria-label="Email" value={email} onChange={(e) => setEmail(e.target.value)} />
        {mode !== 'link' && (
          <input
            className="field"
            type="password"
            autoComplete={mode === 'signup' ? 'new-password' : 'current-password'}
            placeholder={mode === 'signup' ? 'Choose a password (8+ characters)' : 'Password'}
            aria-label="Password"
            value={password}
            onChange={(e) => setPassword(e.target.value)}
          />
        )}
        {msg && (
          <p className={`text-[13px] ${msg.ok ? 'text-[var(--accent-text)]' : 'text-[var(--danger)]'}`} role={msg.ok ? 'status' : 'alert'} data-testid="sign-in-message">
            {msg.text}
          </p>
        )}
        <div className="flex flex-wrap items-center gap-2">
          <GlassButton type="submit" variant="primary" disabled={busy} data-testid="sign-in-submit">
            {busy ? 'Please wait…' : mode === 'signin' ? 'Sign in' : mode === 'signup' ? 'Create account' : 'Send link'}
          </GlassButton>
          {mode === 'signin' && (
            <button
              type="button"
              className="text-[13px] text-[var(--accent-text)]"
              onClick={() =>
                validEmail
                  ? void run(async () => {
                      await sendPasswordReset(email)
                      setMsg({ ok: true, text: `Password reset link sent to ${email.trim()}.` })
                    })
                  : setMsg({ ok: false, text: 'Enter your email first.' })
              }
            >
              Forgot password?
            </button>
          )}
        </div>
      </form>
    </Wrap>
  )
}

const AppleMark = () => (
  <svg width="16" height="16" viewBox="0 0 24 24" aria-hidden fill="currentColor">
    <path d="M16.4 12.6c0-2.4 2-3.6 2.1-3.7-1.1-1.7-2.9-1.9-3.5-1.9-1.5-.2-2.9.9-3.7.9-.8 0-1.9-.9-3.2-.8-1.6 0-3.2 1-4 2.5-1.7 3-.4 7.4 1.2 9.8.8 1.2 1.8 2.5 3 2.4 1.2 0 1.7-.8 3.1-.8 1.5 0 1.9.8 3.2.8 1.3 0 2.2-1.2 3-2.4.9-1.4 1.3-2.7 1.3-2.8-.1 0-2.5-1-2.5-4zM14 5.4c.7-.8 1.1-1.9 1-3-1 0-2.1.7-2.8 1.5-.6.7-1.2 1.8-1 2.9 1.1.1 2.1-.6 2.8-1.4z" />
  </svg>
)
const GoogleMark = () => (
  <svg width="16" height="16" viewBox="0 0 24 24" aria-hidden>
    <path fill="#4285F4" d="M22.5 12.3c0-.8-.1-1.5-.2-2.2H12v4.2h5.9c-.3 1.4-1 2.5-2.2 3.3v2.7h3.5c2.1-1.9 3.3-4.7 3.3-8z" />
    <path fill="#34A853" d="M12 23c3 0 5.5-1 7.3-2.7l-3.5-2.7c-1 .7-2.3 1.1-3.8 1.1-2.9 0-5.4-2-6.3-4.7H2.1v2.8C3.9 20.4 7.7 23 12 23z" />
    <path fill="#FBBC05" d="M5.7 14c-.2-.7-.4-1.4-.4-2s.1-1.4.4-2V7.2H2.1C1.4 8.6 1 10.3 1 12s.4 3.4 1.1 4.8L5.7 14z" />
    <path fill="#EA4335" d="M12 5.4c1.6 0 3.1.6 4.2 1.7l3.1-3.1C17.5 2.1 15 1 12 1 7.7 1 3.9 3.6 2.1 7.2L5.7 10c.9-2.7 3.4-4.6 6.3-4.6z" />
  </svg>
)

/** What was on this device before "Start empty" (kept, never uploaded): add it to this account, or remove it. */
function KeptBeforeSwitch() {
  const [kept, setKept] = useState<{ at: string } | null>(null)
  const [busy, setBusy] = useState(false)
  useEffect(() => {
    void keptBeforeSwitch().then(setKept)
  }, [])
  if (!kept) return null
  const forget = async () => {
    await db.syncMeta.delete(BEFORE_SWITCH_KEY)
    setKept(null)
  }
  return (
    <div className="rounded-[14px] bg-[var(--hover)] p-3 text-[13px]" data-testid="kept-before-switch">
      <p className="mb-2">
        The notebooks that were on this device before you switched accounts ({formatDistanceToNow(new Date(kept.at), { addSuffix: true })}) are still kept here, not in any account.
      </p>
      <div className="flex flex-wrap gap-2">
        <GlassButton
          size="sm"
          variant="primary"
          disabled={busy}
          onClick={async () => {
            setBusy(true)
            try {
              const k = await keptBeforeSwitch()
              const { addFromBackup } = await import('../lib/backup')
              const n = k ? await addFromBackup(k.blob) : 0
              await forget()
              toast(n ? `Added ${n} items to this account` : 'Everything was already here')
              void syncNow()
            } catch (e) {
              toast((e as Error).message)
            } finally {
              setBusy(false)
            }
          }}
        >
          Add them to this account
        </GlassButton>
        <GlassButton
          size="sm"
          variant="glass"
          disabled={busy}
          onClick={async () => {
            if (await confirmDialog({ title: 'Remove them for good?', body: 'The copy kept on this device is erased. Anything the other account already has stays in its cloud.', confirmLabel: 'Remove', danger: true })) await forget()
          }}
        >
          Remove for good
        </GlassButton>
      </div>
    </div>
  )
}

/** Another account's notebooks are on this device: add them, or start empty here. */
export function AccountChoice() {
  return (
    <div className="rounded-[14px] bg-[var(--hover)] p-3 text-[13px]" data-testid="sync-choose">
      <p className="mb-2">
        This device has notebooks from a <b>different account</b>. What should happen to them?
      </p>
      <div className="flex flex-wrap gap-2">
        <GlassButton size="sm" variant="primary" onClick={() => void startSync('upload')}>
          Add them to this account
        </GlassButton>
        <GlassButton
          size="sm"
          variant="glass"
          onClick={async () => {
            if (await confirmDialog({ title: 'Remove them from this device?', body: 'Anything already synced stays in the other account’s cloud, and a copy is kept on this device (Settings › Account) so nothing is lost. This device then shows only this account’s notebooks.', confirmLabel: 'Remove from device', danger: true }))
              void startSync('fresh')
          }}
        >
          Start empty on this device
        </GlassButton>
      </div>
    </div>
  )
}
