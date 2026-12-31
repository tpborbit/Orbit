/* Checks a JWS signed by the App Store: header x5c = [leaf, Apple's intermediate, Apple Root CA G3]. */
import * as x509 from 'npm:@peculiar/x509@1.12.3'

/** SHA-256 of "Apple Root CA - G3" (https://www.apple.com/certificateauthority/) */
export const APPLE_ROOT_G3 = '63343abfb89a6a03ebb57e9b3f5fa7be7c4f5c756f3017b3a8c488c3653e9179'
const LEAF_OID = '1.2.840.113635.100.6.11.1' // App Store receipt signing
const MIDDLE_OID = '1.2.840.113635.100.6.2.1' // Apple Worldwide Developer Relations

export interface Bought {
  bundleId: string
  productId: string
  originalTransactionId: string
  expiresDate?: number
  revocationDate?: number
  appAccountToken?: string
  environment?: string
  signedDate?: number
}

const bytes = (s: string) => Uint8Array.from(atob(s.replace(/-/g, '+').replace(/_/g, '/').padEnd(Math.ceil(s.length / 4) * 4, '=')), (c) => c.charCodeAt(0))
const hex = (b: ArrayBuffer) => [...new Uint8Array(b)].map((x) => x.toString(16).padStart(2, '0')).join('')

export async function check(jws: string, root = APPLE_ROOT_G3): Promise<Bought> {
  const [h, p, s, more] = jws.split('.')
  if (!h || !p || !s || more !== undefined) throw new Error('not a signed transaction')
  const head = JSON.parse(new TextDecoder().decode(bytes(h))) as { alg?: string; x5c?: string[] }
  if (head.alg !== 'ES256' || head.x5c?.length !== 3) throw new Error('wrong kind of signature')
  const [leaf, middle, top] = head.x5c.map((c) => new x509.X509Certificate(c))
  if (hex(await crypto.subtle.digest('SHA-256', top.rawData)) !== root) throw new Error('not Apple’s root')
  const body = JSON.parse(new TextDecoder().decode(bytes(p))) as Bought
  // each one signed by the next, and valid when Apple signed
  const at = new Date(body.signedDate ?? Date.now())
  if (!(await leaf.verify({ publicKey: middle.publicKey, date: at }))) throw new Error('leaf not signed by the intermediate')
  if (!(await middle.verify({ publicKey: top.publicKey, date: at }))) throw new Error('intermediate not signed by the root')
  if (!leaf.getExtension(LEAF_OID) || !middle.getExtension(MIDDLE_OID)) throw new Error('not the App Store’s certificates')
  const key = await leaf.publicKey.export({ name: 'ECDSA', namedCurve: 'P-256' }, ['verify'])
  if (!(await crypto.subtle.verify({ name: 'ECDSA', hash: 'SHA-256' }, key, bytes(s), new TextEncoder().encode(`${h}.${p}`)))) throw new Error('signature doesn’t match')
  return body
}
