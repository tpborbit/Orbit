/* The cloud side of sync, behind a small interface so the engine can be tested against an
 * in-memory server. The real implementation uses Supabase (Postgres `records` table + Storage). */
import { OrbitNative, isIosApp } from '../native'
import { createClient, isAuthRetryableFetchError, type SupabaseClient } from '@supabase/supabase-js'

export interface RemoteRow {
  tbl: string
  key: string
  /** the record (without file bytes); null when deleted */
  data: unknown
  deleted: boolean
  /** server revision (increasing); set by the server */
  rev?: number
}

export interface SyncUser {
  id: string
  email: string | null
  /** when the account was made (ISO) */
  since?: string
}

export type AccessStatus = 'approved' | 'pending' | 'denied'

export interface AccessRequest {
  email: string | null
  status: AccessStatus
  token: string
  requested_at: string
  decided_at: string | null
}

/** thrown when the sign-in server can't be reached (offline, no internet on the Wi-Fi…) —
 *  as opposed to "nobody is signed in" (user() returns null) */
export class OfflineError extends Error {
  offline = true
}
export const isOffline = (e: unknown) => !!(e && typeof e === 'object' && 'offline' in e) || (e instanceof TypeError && /fetch|network|load/i.test(e.message))

export interface CloudSpace {
  used: number
  cap: number
}
export interface SyncBackend {
  /** the signed-in account; null = signed out; throws OfflineError when that can't be checked */
  user(): Promise<SyncUser | null>
  /** whether the admin has let this account in (backends without it treat everyone as approved) */
  access?(): Promise<AccessStatus>
  /** admin only: everyone who asked to join (null when this account isn't the admin) */
  accessRequests?(): Promise<AccessRequest[] | null>
  /** may this account approve others? */
  isAdmin?(): Promise<boolean>
  /** admin only */
  reviewAccess?(token: string, approve: boolean): Promise<AccessStatus>
  /** live updates: call `onPing` when another device of this account has uploaded changes; returns unsubscribe */
  subscribe?(onPing: () => void): () => void
  /** tell this account's other devices that new changes are waiting */
  ping?(): void
  push(rows: RemoteRow[]): Promise<void>
  /** rows with rev > since, oldest first */
  pull(since: number, limit: number): Promise<RemoteRow[]>
  uploadFile(id: string, blob: Blob): Promise<void>
  downloadFile(id: string): Promise<Blob>
  /** room for files in this account's cloud, in bytes (null: the server doesn't say) */
  space?(): Promise<CloudSpace | null>
  planProof?(proofs: string[]): Promise<void>
  /** files deleted for good */
  removeFiles?(ids: string[]): Promise<void>
  /** everything of this account in the cloud, and the account itself */
  deleteAccount?(): Promise<void>
}

/* Orbit's Supabase project. Both values are public by design (the publishable key only allows
 * what Row Level Security permits — each user reaches only their own rows/files), so they live in
 * the code and every deploy works without extra setup. Vercel env vars can override them. */
const DEFAULT_URL = 'https://xxpwplhjtanrtpxlfsnd.supabase.co'
const DEFAULT_KEY = 'sb_publishable_aoKc4C3aLhegZvJxJ4qZBA_jmZYKqzf'
const URL_ = (import.meta.env.VITE_SUPABASE_URL as string | undefined) || DEFAULT_URL
const KEY = ((import.meta.env.VITE_SUPABASE_PUBLISHABLE_KEY ?? import.meta.env.VITE_SUPABASE_ANON_KEY) as string | undefined) || DEFAULT_KEY

/** true when this build has a Supabase project configured (Vercel env vars) */
const supabaseConfigured = !!(URL_ && KEY)
/** sync is available (Supabase configured, or a test server installed) */
export const cloudConfigured = supabaseConfigured || !!(window as unknown as { __orbitSyncBackend?: unknown }).__orbitSyncBackend

export type OAuthProvider = 'google' | 'apple'
let providers: Promise<OAuthProvider[]> | null = null
const WAYS = 'samut-sign-in-ways'
/** what the server said last time (Google before it was ever asked): the buttons are there at once, also on a slow connection */
export function lastProviders(): OAuthProvider[] {
  try {
    const l = JSON.parse(localStorage.getItem(WAYS) ?? 'null') as OAuthProvider[] | null
    if (l) return l
  } catch {
    /* ignore */
  }
  return supabaseConfigured ? ['google'] : []
}
/** the "Continue with …" providers switched on in Supabase → Authentication → Providers
 * (a button for one that's off would only open an error page) */
export function enabledProviders(): Promise<OAuthProvider[]> {
  if (!supabaseConfigured) return Promise.resolve([])
  providers ??= fetch(`${URL_}/auth/v1/settings`, { headers: { apikey: KEY! } })
    .then((r) => (r.ok ? r.json() : Promise.reject(new Error(String(r.status)))))
    .then(async (s: { external?: Record<string, boolean> }) => {
      // (in the app, Apple's own sheet: only in a build signed for it)
      const apple = !isIosApp || (await OrbitNative.signInWays().then((w) => w.apple, () => false))
      const l = (['apple', 'google'] as const).filter((p) => s.external?.[p] && (p !== 'apple' || apple))
      try {
        localStorage.setItem(WAYS, JSON.stringify(l))
      } catch {
        /* ignore */
      }
      return l
    })
    .catch(() => {
      providers = null // offline: ask again next time
      return lastProviders()
    })
  return providers
}

let client: SupabaseClient | null = null
export function supabase(): SupabaseClient | null {
  if (!supabaseConfigured) return null
  if (!client)
    client = createClient(URL_!, KEY!, {
      // PKCE puts the sign-in result in `?code=` — compatible with the app's #/hash routes
      auth: { flowType: 'pkce', persistSession: true, autoRefreshToken: true, detectSessionInUrl: true },
    })
  return client
}

const BUCKET = 'files'

class SupabaseBackend implements SyncBackend {
  private sb: SupabaseClient
  constructor(sb: SupabaseClient) {
    this.sb = sb
  }
  async user() {
    const { data, error } = await this.sb.auth.getSession()
    const u = data.session?.user
    if (u) return { id: u.id, email: u.email ?? null, since: u.created_at }
    // an expired sign-in that couldn't be refreshed because there's no internet: still signed in
    // (the saved sign-in stays on the device and refreshes once the connection is back)
    if (error && (isAuthRetryableFetchError(error) || isOffline(error))) throw new OfflineError(error.message)
    if (!navigator.onLine && this.hasSavedSignIn()) throw new OfflineError('offline')
    return null
  }
  private hasSavedSignIn() {
    try {
      return Object.keys(localStorage).some((k) => /^sb-.*-auth-token$/.test(k) && !!localStorage.getItem(k))
    } catch {
      return false
    }
  }
  async access(): Promise<AccessStatus> {
    const u = await this.user()
    if (!u) return 'pending'
    const { data, error } = await this.sb.from('access').select('status').eq('user_id', u.id).maybeSingle()
    if (error) throw new Error(error.message)
    return ((data?.status as AccessStatus | undefined) ?? 'pending')
  }
  async isAdmin() {
    const { data, error } = await this.sb.rpc('is_admin')
    if (error) throw new Error(error.message)
    return !!data
  }
  async accessRequests() {
    if (!(await this.isAdmin())) return null
    const { data, error } = await this.sb.rpc('access_requests')
    if (error) throw new Error(error.message)
    return (data ?? []) as AccessRequest[]
  }
  async reviewAccess(token: string, approve: boolean) {
    const { data, error } = await this.sb.rpc('review_access', { t: token, approve })
    if (error) throw new Error(/not found/i.test(error.message) ? 'This request no longer exists.' : /only the orbit admin/i.test(error.message) ? 'Only the Samut admin can do this. Sign in with the admin account.' : error.message)
    return data as AccessStatus
  }
  private channel: ReturnType<SupabaseClient['channel']> | null = null
  private device = Math.random().toString(36).slice(2)
  subscribe(onPing: () => void) {
    let stopped = false
    void this.user().then((u) => {
      if (!u || stopped) return
      // a private-to-the-account broadcast channel; it only carries "something changed" — the data
      // itself still comes through the database, protected per account
      const ch = this.sb.channel(`orbit-sync-${u.id}`, { config: { broadcast: { self: false } } })
      ch.on('broadcast', { event: 'changed' }, (m) => {
        if ((m.payload as { from?: string })?.from !== this.device) onPing()
      }).subscribe()
      this.channel = ch
    })
    return () => {
      stopped = true
      if (this.channel) void this.sb.removeChannel(this.channel)
      this.channel = null
    }
  }
  ping() {
    void this.channel?.send({ type: 'broadcast', event: 'changed', payload: { from: this.device } })
  }
  async push(rows: RemoteRow[]) {
    const u = await this.user()
    if (!u) throw new Error('Not signed in')
    const { error } = await this.sb.from('records').upsert(
      rows.map((r) => ({ user_id: u.id, tbl: r.tbl, key: r.key, data: r.data, deleted: r.deleted })),
      { onConflict: 'user_id,tbl,key' },
    )
    if (error) throw new Error(error.message)
  }
  async pull(since: number, limit: number) {
    const { data, error } = await this.sb.from('records').select('tbl,key,data,deleted,rev').gt('rev', since).order('rev', { ascending: true }).limit(limit)
    if (error) throw new Error(error.message)
    return (data ?? []) as RemoteRow[]
  }
  async uploadFile(id: string, blob: Blob) {
    const u = await this.user()
    if (!u) throw new Error('Not signed in')
    const { error } = await this.sb.storage.from(BUCKET).upload(`${u.id}/${id}`, blob, { upsert: true, contentType: blob.type || 'application/octet-stream' })
    if (error) throw new Error(error.message)
  }
  async downloadFile(id: string) {
    const u = await this.user()
    if (!u) throw new Error('Not signed in')
    const { data, error } = await this.sb.storage.from(BUCKET).download(`${u.id}/${id}`)
    if (error || !data) throw new Error(error?.message ?? 'download failed')
    return data
  }
  async space() {
    const { data, error } = await this.sb.rpc('my_cloud_space')
    const r = (Array.isArray(data) ? data[0] : data) as { used: number; cap: number } | null | undefined
    return error || !r ? null : { used: Number(r.used), cap: Number(r.cap) }
  }
  /** Apple's signed words for what was bought: the server checks them and gives this account its room */
  async planProof(proofs: string[]) {
    const { error } = await this.sb.functions.invoke('plan', { body: { proofs } })
    if (error) throw new Error(error.message)
  }
  async removeFiles(ids: string[]) {
    const u = await this.user()
    if (!u || !ids.length) return
    const { error } = await this.sb.storage.from(BUCKET).remove(ids.map((id) => `${u.id}/${id}`))
    if (error) throw new Error(error.message)
  }
  async deleteAccount() {
    const u = await this.user()
    if (!u) throw new Error('Not signed in')
    // Asked first: with files still there the server says so and does nothing; if it can't delete accounts (yet),
    // not one file is touched
    const { error: e0 } = await this.sb.rpc('delete_my_account')
    if (!e0) return
    if (!/files are still there/i.test(e0.message)) throw new Error(e0.message)
    // the files (the account's own right to remove them goes with the account)
    for (let round = 0; ; round++) {
      const { data, error } = await this.sb.storage.from(BUCKET).list(u.id, { limit: 500 })
      if (error) throw new Error(error.message)
      if (!data?.length) break
      if (round > 400) throw new Error('Some files couldn’t be removed')
      const { error: e2 } = await this.sb.storage.from(BUCKET).remove(data.map((f) => `${u.id}/${f.name}`))
      if (e2) throw new Error(e2.message)
    }
    const { error } = await this.sb.rpc('delete_my_account')
    if (error) throw new Error(error.message)
  }
}

/** the server side of "Delete my account" (supabase/migrations/20261226_delete_my_account.sql) is in place */
export const ACCOUNT_DELETE_READY = true

/** Tests can install their own backend on window before the app starts. */
export function getBackend(): SyncBackend | null {
  const test = (window as unknown as { __orbitSyncBackend?: SyncBackend }).__orbitSyncBackend
  if (test) return test
  const sb = supabase()
  return sb ? new SupabaseBackend(sb) : null
}
