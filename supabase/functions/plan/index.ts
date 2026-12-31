/* What was bought, told by the app and checked here: each proof is Apple's own signed words (a StoreKit 2 transaction).
 * The signature and Apple's certificates are checked before anything is written, so a made-up proof gives nothing.
 * It holds no secret keys: SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY are there in every Supabase function. */
import { createClient } from 'npm:@supabase/supabase-js@2'
import { check } from './check.ts'

const PRODUCTS = new Set(['com.samutnotes.app.yearly', 'com.samutnotes.app.monthly', 'com.samutnotes.app.lifetime', 'com.samutnotes.app.cloud.yearly'])
const cors = { 'Access-Control-Allow-Origin': '*', 'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type' }
const say = (status: number, body: unknown) => new Response(JSON.stringify(body), { status, headers: { ...cors, 'Content-Type': 'application/json' } })

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: cors })
  if (req.method !== 'POST') return say(405, { error: 'POST only' })
  const admin = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!, { auth: { persistSession: false } })
  const { data: who } = await admin.auth.getUser((req.headers.get('Authorization') ?? '').replace(/^Bearer /i, ''))
  if (!who.user) return say(401, { error: 'Sign in first' })
  const body = (await req.json().catch(() => ({}))) as { proofs?: unknown }
  const proofs = (Array.isArray(body.proofs) ? body.proofs : []).filter((p): p is string => typeof p === 'string' && p.length < 20_000).slice(0, 8)
  const kept: string[] = []
  for (const p of proofs) {
    try {
      const t = await check(p)
      if (t.bundleId !== 'com.samutnotes.app' || !PRODUCTS.has(t.productId)) continue
      // bought for another Samut account (Family or a shared iPad): that one keeps it
      if (t.appAccountToken && t.appAccountToken.toLowerCase() !== who.user.id.toLowerCase()) continue
      const row = {
        user_id: who.user.id,
        product: t.productId,
        original_id: t.originalTransactionId,
        expires_at: t.expiresDate ? new Date(t.expiresDate).toISOString() : null,
        revoked: !!t.revocationDate,
        sandbox: t.environment !== 'Production',
        checked_at: new Date().toISOString(),
      }
      // one purchase, one account: a purchase already used by another account stays there
      const { data: other } = await admin.from('plans').select('user_id, expires_at').eq('original_id', t.originalTransactionId).maybeSingle()
      if (other && other.user_id !== who.user.id) continue
      // an older proof never takes the place of a newer one
      if (other?.expires_at && row.expires_at && !row.revoked && new Date(other.expires_at) > new Date(row.expires_at)) continue
      const { error } = await admin.from('plans').upsert(row, { onConflict: 'original_id' })
      if (error) throw error
      kept.push(t.productId)
    } catch (e) {
      console.warn('proof refused', e instanceof Error ? e.message : e)
    }
  }
  return say(200, { kept })
})
