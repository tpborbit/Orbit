/* Invite-only access:
 * - WaitingForApproval: what a signed-in but not-yet-approved account sees (instead of the app)
 * - ApprovePage (#/approve?t=…): opened from the admin's email; approve or decline one request
 * - AccessRequestsSection: the admin's list of requests in Settings (hidden for everyone else)
 * The database enforces it too: unapproved accounts can't read or write any synced data. */
import { OrbitNative, isIosApp } from '../native'
import { useCallback, useEffect, useState } from 'react'
import { useNavigate, useSearchParams } from 'react-router-dom'
import { Check, Clock, LogOut, RefreshCw, X } from 'lucide-react'
import { GlassButton, GlassPanel, toast } from '../components/glass'
import { getBackend, type AccessRequest, type AccessStatus } from './backend'
import { startSync, useSync } from './engine'
import { signOut } from './auth'

const TOKEN_KEY = 'orbit-approve-token'

/** remember an approval link across sign-in (Google / magic-link sign-in come back without the #/approve route) */
export function rememberApproveLink() {
  const m = /^#\/approve\?(.*)$/.exec(location.hash)
  const t = m && new URLSearchParams(m[1]).get('t')
  if (!t) return
  try {
    sessionStorage.setItem(TOKEN_KEY, t)
  } catch {
    /* ignore */
  }
}

/** after sign-in: continue to the approval the admin opened from the email */
export function ResumeApproveLink() {
  const nav = useNavigate()
  useEffect(() => {
    let t: string | null = null
    try {
      t = sessionStorage.getItem(TOKEN_KEY)
      sessionStorage.removeItem(TOKEN_KEY)
    } catch {
      /* ignore */
    }
    if (t && !location.hash.startsWith('#/approve')) nav(`/approve?t=${encodeURIComponent(t)}`, { replace: true })
    // once, right after sign-in (useNavigate changes on every navigation)
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [])
  return null
}

export function WaitingForApproval({ status }: { status: AccessStatus }) {
  const email = useSync((s) => s.user?.email)
  const [busy, setBusy] = useState(false)
  const check = useCallback(async () => {
    setBusy(true)
    try {
      await startSync()
    } finally {
      setBusy(false)
    }
  }, [])
  // check again when the person comes back to Orbit, and every 30 s while it's open
  useEffect(() => {
    const onVis = () => document.visibilityState === 'visible' && void startSync()
    document.addEventListener('visibilitychange', onVis)
    const id = window.setInterval(onVis, 30_000)
    return () => {
      document.removeEventListener('visibilitychange', onVis)
      window.clearInterval(id)
    }
  }, [])
  const denied = status === 'denied'
  return (
    <div className="flex flex-col gap-3 p-5" data-testid={denied ? 'access-denied' : 'access-pending'}>
      <div className="flex items-center gap-2 text-[17px] font-semibold">
        {denied ? <X size={18} className="text-[var(--danger)]" /> : <Clock size={18} className="text-[var(--accent)]" />}
        {denied ? 'Access not approved' : 'Waiting for approval'}
      </div>
      <p className="text-[14px] text-[var(--text-2)]">
        {denied ? (
          <>The admin didn’t approve {email ?? 'this account'} for Orbit. If you think this is a mistake, contact them directly.</>
        ) : (
          <>
            Orbit is invite-only. We’ve sent your request for <b>{email ?? 'this account'}</b> to the admin. You can start as soon as it’s approved — this page checks
            automatically.
          </>
        )}
      </p>
      <div className="flex flex-wrap gap-2">
        {!denied && (
          <GlassButton size="sm" variant="primary" icon={<RefreshCw size={15} className={busy ? 'animate-spin' : ''} />} disabled={busy} onClick={() => void check()}>
            Check again
          </GlassButton>
        )}
        <GlassButton size="sm" variant="ghost" icon={<LogOut size={15} />} onClick={() => void signOut()}>
          Sign out
        </GlassButton>
      </div>
    </div>
  )
}

const when = (iso: string | null) => (iso ? new Date(iso).toLocaleString(undefined, { dateStyle: 'medium', timeStyle: 'short' }) : '')

function StatusPill({ status }: { status: AccessStatus }) {
  const map = { pending: ['Waiting', 'bg-[var(--accent-soft)] text-[var(--accent)]'], approved: ['Approved', 'bg-[#34c759]/15 text-[#248a3d]'], denied: ['Declined', 'bg-[var(--danger)]/12 text-[var(--danger)]'] } as const
  const [label, cls] = map[status]
  return <span className={`shrink-0 rounded-full px-2 py-0.5 text-[12px] font-medium ${cls}`}>{label}</span>
}

function useRequests() {
  const [rows, setRows] = useState<AccessRequest[] | null | undefined>(undefined)
  const [err, setErr] = useState<string | null>(null)
  const load = useCallback(async () => {
    const b = getBackend()
    if (!b?.accessRequests) return setRows(null)
    try {
      setRows(await b.accessRequests())
      setErr(null)
    } catch (e) {
      setErr((e as Error).message)
      setRows(null)
    }
  }, [])
  useEffect(() => {
    void load()
  }, [load])
  return { rows, err, load }
}

async function review(token: string, approve: boolean) {
  const b = getBackend()
  if (!b?.reviewAccess) throw new Error('Cloud sync isn’t set up.')
  return b.reviewAccess(token, approve)
}

/** Settings → "People with access" (admin only) */
export function AccessRequestsSection() {
  const { rows, load } = useRequests()
  const [busy, setBusy] = useState<string | null>(null)
  if (!rows) return null // not the admin (or not signed in)
  const pending = rows.filter((r) => r.status === 'pending').length
  const act = async (r: AccessRequest, approve: boolean) => {
    setBusy(r.token)
    try {
      await review(r.token, approve)
      toast(approve ? `${r.email} can now use Orbit` : `${r.email} declined`)
      await load()
    } catch (e) {
      toast((e as Error).message, 'error')
    } finally {
      setBusy(null)
    }
  }
  return (
    <GlassPanel className="mt-3" data-testid="access-requests">
      <div className="flex items-center gap-2 px-4 pt-3 text-[15px] font-semibold">
        People with access
        {pending > 0 && <span className="rounded-full bg-[var(--danger)] px-1.5 text-[12px] text-white">{pending}</span>}
      </div>
      <p className="px-4 pb-2 text-[12px] text-[var(--text-2)]">Orbit is invite-only. New accounts wait here (and you get an email) until you approve them.</p>
      <ul className="flex flex-col">
        {rows.map((r) => (
          <li key={r.token} className="flex flex-wrap items-center gap-2 border-t border-[var(--separator)] px-4 py-2.5" data-testid="access-row">
            <div className="min-w-0 flex-1">
              <div className="truncate text-[14px]">{r.email}</div>
              <div className="text-[12px] text-[var(--text-3)]">Asked {when(r.requested_at)}</div>
            </div>
            <StatusPill status={r.status} />
            {r.status !== 'approved' && (
              <GlassButton size="sm" variant="primary" icon={<Check size={15} />} disabled={busy === r.token} onClick={() => void act(r, true)} aria-label={`Approve ${r.email}`}>
                Approve
              </GlassButton>
            )}
            {r.status !== 'denied' && (
              <GlassButton size="sm" variant="ghost" icon={<X size={15} />} disabled={busy === r.token} onClick={() => void act(r, false)} aria-label={r.status === 'approved' ? `Remove ${r.email}` : `Decline ${r.email}`}>
                {r.status === 'approved' ? 'Remove' : 'Decline'}
              </GlassButton>
            )}
          </li>
        ))}
      </ul>
    </GlassPanel>
  )
}

/** #/approve?t=… — opened from the "wants to join" email */
export function ApprovePage() {
  return isIosApp ? <NativeApprove /> : <WebApprovePage />
}

/** iPad: the native list of people with access, with this request marked */
function NativeApprove() {
  const [params] = useSearchParams()
  const nav = useNavigate()
  useEffect(() => {
    void OrbitNative.shellReply({ json: JSON.stringify({ kind: 'openAccess', token: params.get('t') ?? '' }) })
    nav('/settings', { replace: true })
    // once
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [])
  return null
}

function WebApprovePage() {
  const [params] = useSearchParams()
  const token = params.get('t') ?? ''
  const nav = useNavigate()
  const { rows, err } = useRequests()
  const [done, setDone] = useState<AccessStatus | null>(null)
  const [busy, setBusy] = useState(false)
  const [actErr, setActErr] = useState<string | null>(null)
  const r = rows?.find((x) => x.token === token)
  const act = async (approve: boolean) => {
    setBusy(true)
    setActErr(null)
    try {
      setDone(await review(token, approve))
    } catch (e) {
      setActErr((e as Error).message)
    } finally {
      setBusy(false)
    }
  }
  let body
  if (rows === undefined) body = <p className="text-[14px] text-[var(--text-2)]">Loading…</p>
  else if (rows === null) body = <p className="text-[14px] text-[var(--danger)]">{err ?? 'Only the Orbit admin can approve requests. Sign in with the admin account.'}</p>
  else if (!r) body = <p className="text-[14px] text-[var(--text-2)]">This request no longer exists.</p>
  else {
    const status = done ?? r.status
    body = (
      <>
        <p className="text-[14px]">
          <b>{r.email}</b> asked to join Orbit on {when(r.requested_at)}.
        </p>
        <div className="flex items-center gap-2 text-[13px] text-[var(--text-2)]">
          Status: <StatusPill status={status} />
        </div>
        {done ? (
          <p className="text-[14px]" role="status">
            {done === 'approved' ? `Approved — ${r.email} can open Orbit now.` : `Declined — ${r.email} can’t use Orbit.`}
          </p>
        ) : (
          <div className="flex flex-wrap gap-2">
            {status !== 'approved' && (
              <GlassButton variant="primary" icon={<Check size={16} />} disabled={busy} onClick={() => void act(true)}>
                Approve
              </GlassButton>
            )}
            {status !== 'denied' && (
              <GlassButton variant="ghost" icon={<X size={16} />} disabled={busy} onClick={() => void act(false)}>
                {status === 'approved' ? 'Remove access' : 'Decline'}
              </GlassButton>
            )}
          </div>
        )}
        {actErr && (
          <p className="text-[13px] text-[var(--danger)]" role="alert">
            {actErr}
          </p>
        )}
      </>
    )
  }
  return (
    <div className="mx-auto flex w-full max-w-[520px] flex-col gap-3 p-6" data-testid="approve-page">
      <GlassPanel>
        <div className="flex flex-col gap-3 p-5">
          <div className="text-[18px] font-semibold">Access request</div>
          {body}
          <GlassButton size="sm" variant="ghost" className="self-start" onClick={() => nav('/settings')}>
            See everyone with access
          </GlassButton>
        </div>
      </GlassPanel>
    </div>
  )
}
