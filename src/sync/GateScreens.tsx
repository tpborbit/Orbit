/* The sign-in page as on iPhone (Shell/ShellGate.swift): a sheet of ruled paper held by a strip of tape, the blue
 * notebook as a sticker, "Create account | Sign in". On Android: Google and email. */
import { Cloud, CircleCheck, Lock } from 'lucide-react'
import { useEffect, useState, type ReactNode } from 'react'
import { toast } from '../components/glass/toast'
import { isAndroidApp, isNativeApp } from '../native'
import { sendMagicLink, sendPasswordReset, signInWith, signInWithPassword, signUp } from './auth'
import { enabledProviders, lastProviders, type OAuthProvider } from './backend'
import { setNoAccount } from './noAccount'
import './gate.css'

const SITE = 'https://orbit-app-pb-e2c0.vercel.app'
/** someone has signed in here before: the page opens on "Sign in" */
export const SIGNED_IN_ONCE = 'samut-signed-in-once'

export function GateSheet({ children, big }: { children: ReactNode; big?: boolean }) {
  return (
    <div className="gate" data-testid="auth-gate">
      <div className="gate-col">
        <div className="gate-sheet">
          <span className="gate-tape" aria-hidden />
          <img src="./samut-books.png" alt="" className={`gate-books ${big ? 'gate-books-big' : ''}`} />
          <h1 className="gate-name">Samut</h1>
          {children}
        </div>
      </div>
    </div>
  )
}

const validEmail = (e: string) => /^\S+@\S+\.\S+$/.test(e.trim())

export function GateSignIn({ online }: { online: boolean }) {
  const [fresh, setFresh] = useState(() => !localStorage.getItem(SIGNED_IN_ONCE) && !localStorage.getItem('orbit-last-user'))
  const [withPassword, setWithPassword] = useState(false)
  const [email, setEmail] = useState('')
  const [password, setPassword] = useState('')
  const [busy, setBusy] = useState(false)
  const [msg, setMsg] = useState<{ ok: boolean; text: string } | null>(null)
  const [providers, setProviders] = useState<OAuthProvider[]>(lastProviders)
  useEffect(() => {
    let live = true
    void enabledProviders().then((p) => live && setProviders(p))
    return () => {
      live = false
    }
  }, [online])
  // (Apple's sign-in isn't offered in the Android app)
  const ways = providers.filter((p) => !(isAndroidApp && p === 'apple'))
  const form = withPassword || !ways.length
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
  const turn = (on: boolean) => {
    setWithPassword(on)
    setMsg(null)
  }
  const submit = () => {
    if (!validEmail(email)) return setMsg({ ok: false, text: 'Enter a valid email address.' })
    if (password.length < 8) return setMsg({ ok: false, text: 'Use at least 8 characters for the password.' })
    void run(async () => {
      if (!fresh) return signInWithPassword(email, password)
      const needsConfirm = await signUp(email, password)
      if (needsConfirm) setMsg({ ok: true, text: `Almost done — confirm your email from the message we sent to ${email.trim()}, then sign in.` })
      else toast('Account created — syncing now.', 'success')
    })
  }
  const emailed = (send: (e: string) => Promise<unknown>, said: string) => {
    if (!validEmail(email)) return setMsg({ ok: false, text: 'Enter your email first.' })
    void run(async () => {
      await send(email)
      setMsg({ ok: true, text: `${said} ${email.trim()}.` })
    })
  }
  const line = fresh ? 'Make your free account' : form ? 'Sign in with your email' : 'Welcome back'
  return (
    <div data-testid="sign-in" className="gate-body">
      <div className="gate-seg" role="radiogroup" aria-label="New or back">
        {([[true, 'Create account'], [false, 'Sign in']] as const).map(([v, words]) => (
          <button key={words} type="button" role="radio" aria-checked={fresh === v} onClick={() => (setFresh(v), turn(false))}>
            {words}
          </button>
        ))}
      </div>
      <p className="gate-line">{line}</p>
      {fresh && !form && (
        <ul className="gate-why">
          <li>
            <CircleCheck size={17} aria-hidden />
            Tasks, planner and cards on all your devices
          </li>
          <li>
            <Cloud size={17} aria-hidden />
            Notebooks sync to your other devices
          </li>
          <li>
            <Lock size={17} aria-hidden />
            No new password and no ads
          </li>
        </ul>
      )}
      {!online && <p className="gate-bad">You’re offline. Connect to the internet to sign in.</p>}
      {!withPassword &&
        ways.map((w) => (
          <button key={w} type="button" className={`gate-provider gate-${w}`} disabled={busy} onClick={() => void run(() => signInWith(w))}>
            {w === 'google' && <img src="./google-g.png" alt="" />}
            Continue with {w === 'google' ? 'Google' : 'Apple'}
          </button>
        ))}
      {form && (
        <form
          className="gate-body"
          noValidate
          onSubmit={(e) => {
            e.preventDefault()
            submit()
          }}
        >
          <input className="gate-field" type="email" autoComplete="email" placeholder="you@example.com" aria-label="Email" value={email} onChange={(e) => setEmail(e.target.value)} />
          <input className="gate-field" type="password" autoComplete={fresh ? 'new-password' : 'current-password'} placeholder={fresh ? 'Choose a password (8+ characters)' : 'Password'} aria-label="Password" value={password} onChange={(e) => setPassword(e.target.value)} />
          <button type="submit" className="gate-primary" disabled={busy} data-testid="sign-in-submit">
            {busy ? 'Please wait…' : fresh ? 'Create account' : 'Sign in'}
          </button>
        </form>
      )}
      {msg && (
        <p className={msg.ok ? 'gate-good' : 'gate-bad'} role={msg.ok ? 'status' : 'alert'} data-testid="sign-in-message">
          {msg.text}
        </p>
      )}
      {!form && (
        <button type="button" className="gate-small gate-quiet" onClick={() => turn(true)}>
          {fresh ? 'Create an account with email' : 'Sign in with a password'}
        </button>
      )}
      {form && !fresh && (
        <div className="gate-row">
          <button type="button" className="gate-small" onClick={() => emailed(sendPasswordReset, 'Password reset link sent to')}>
            Forgot password?
          </button>
          {!isNativeApp && (
            <button type="button" className="gate-small" onClick={() => emailed(sendMagicLink, 'We sent a sign-in link to')}>
              Email me a link
            </button>
          )}
        </div>
      )}
      {form && !!ways.length && (
        <button type="button" className="gate-small" onClick={() => turn(false)}>
          {ways.includes('apple') ? 'Use Apple or Google' : 'Use Google'}
        </button>
      )}
      {fresh && (
        <p className="gate-agree">
          By creating an account you agree to the{' '}
          <a href={`${SITE}/terms.html`} target="_blank" rel="noreferrer">
            Terms
          </a>{' '}
          and{' '}
          <a href={`${SITE}/privacy.html`} target="_blank" rel="noreferrer">
            Privacy
          </a>
          .
        </p>
      )}
      {isNativeApp && (
        <>
          <button type="button" className="gate-skip" onClick={() => setNoAccount(true)}>
            Not now
          </button>
          <p className="gate-agree">No account needed to write. Notes stay on this {window.innerWidth >= 600 ? 'tablet' : 'phone'}.</p>
        </>
      )}
    </div>
  )
}
