/* Low-level readers for other note apps' files: Apple binary property lists (Notability), protobuf records,
 * Apple's LZ4 "bv41" blocks and GoodNotes' "tpl" typed blobs (GoodNotes 6). Schema-less on purpose:
 * neither app publishes its format, so the importers read only the parts they understand. */

// ---------- binary plist (bplist00) ----------

export class Uid {
  readonly id: number
  constructor(id: number) {
    this.id = id
  }
}
export type PlistValue = null | boolean | number | bigint | string | Uint8Array | Date | Uid | PlistValue[] | { [k: string]: PlistValue }

export function parseBplist(buf: Uint8Array): PlistValue {
  const dv = new DataView(buf.buffer, buf.byteOffset, buf.byteLength)
  if (new TextDecoder().decode(buf.subarray(0, 6)) !== 'bplist') throw new Error('Not a property list')
  const t = buf.length - 32
  const offSize = buf[t + 6]
  const refSize = buf[t + 7]
  const num = Number(dv.getBigUint64(t + 8))
  const top = Number(dv.getBigUint64(t + 16))
  const tableAt = Number(dv.getBigUint64(t + 24))
  const uint = (at: number, n: number) => {
    let v = 0
    for (let i = 0; i < n; i++) v = v * 256 + buf[at + i]
    return v
  }
  const offsets: number[] = []
  for (let i = 0; i < num; i++) offsets.push(uint(tableAt + i * offSize, offSize))
  const cache = new Map<number, PlistValue>()
  const obj = (ref: number): PlistValue => {
    if (cache.has(ref)) return cache.get(ref)!
    const at = offsets[ref]
    const m = buf[at]
    const hi = m >> 4
    const lo = m & 15
    // a length: in the low nibble, or (0xF) an int object right after the marker
    const len = (): [number, number] => {
      if (lo !== 15) return [lo, at + 1]
      const n = 1 << (buf[at + 1] & 15)
      return [uint(at + 2, n), at + 2 + n]
    }
    let v: PlistValue
    switch (hi) {
      case 0:
        v = lo === 8 ? false : lo === 9 ? true : null
        break
      case 1: {
        const n = 1 << lo
        v = n === 8 ? Number(dv.getBigInt64(at + 1)) : n === 16 ? Number(dv.getBigInt64(at + 9)) : uint(at + 1, n)
        break
      }
      case 2:
        v = lo === 2 ? dv.getFloat32(at + 1) : dv.getFloat64(at + 1)
        break
      case 3:
        v = new Date((dv.getFloat64(at + 1) + 978307200) * 1000)
        break
      case 4: {
        const [n, s] = len()
        v = buf.subarray(s, s + n)
        break
      }
      case 5: {
        const [n, s] = len()
        v = new TextDecoder('latin1').decode(buf.subarray(s, s + n))
        break
      }
      case 6: {
        const [n, s] = len()
        let str = ''
        for (let i = 0; i < n; i++) str += String.fromCharCode(dv.getUint16(s + i * 2))
        v = str
        break
      }
      case 8:
        v = new Uid(uint(at + 1, lo + 1))
        break
      case 10: {
        const [n, s] = len()
        const arr: PlistValue[] = []
        cache.set(ref, arr)
        for (let i = 0; i < n; i++) arr.push(obj(uint(s + i * refSize, refSize)))
        return arr
      }
      case 13: {
        const [n, s] = len()
        const d: { [k: string]: PlistValue } = {}
        cache.set(ref, d)
        for (let i = 0; i < n; i++) d[String(obj(uint(s + i * refSize, refSize)))] = obj(uint(s + (n + i) * refSize, refSize))
        return d
      }
      default:
        v = null
    }
    cache.set(ref, v)
    return v
  }
  return obj(top)
}

/** an XML property list (or a binary one) → values */
export function parsePlist(buf: Uint8Array): PlistValue {
  if (buf[0] === 0x62) return parseBplist(buf)
  const doc = new DOMParser().parseFromString(new TextDecoder().decode(buf), 'application/xml')
  const val = (el: Element): PlistValue => {
    switch (el.tagName) {
      case 'dict': {
        const out: { [k: string]: PlistValue } = {}
        const kids = [...el.children]
        for (let i = 0; i + 1 < kids.length; i += 2) out[kids[i].textContent ?? ''] = val(kids[i + 1])
        return out
      }
      case 'array':
        return [...el.children].map(val)
      case 'string':
        return el.textContent ?? ''
      case 'integer':
      case 'real':
        return Number(el.textContent)
      case 'true':
        return true
      case 'false':
        return false
      case 'date':
        return new Date(el.textContent ?? '')
      default:
        return null
    }
  }
  const root = doc.documentElement?.firstElementChild
  return root ? val(root) : null
}

/** NSKeyedArchiver: follow UIDs into $objects, unwrap NSArray / NSDictionary / NSData / NSString */
export class Archive {
  readonly objects: PlistValue[]
  constructor(root: PlistValue) {
    this.objects = ((root as { $objects?: PlistValue[] })?.$objects ?? []) as PlistValue[]
  }
  get(v: PlistValue | undefined): PlistValue {
    return v instanceof Uid ? this.objects[v.id] : (v ?? null)
  }
  obj(v: PlistValue | undefined): Record<string, PlistValue> | null {
    const o = this.get(v)
    return o && typeof o === 'object' && !(o instanceof Uint8Array) && !Array.isArray(o) && !(o instanceof Date) && !(o instanceof Uid) ? (o as Record<string, PlistValue>) : null
  }
  str(v: PlistValue | undefined): string | null {
    const o = this.get(v)
    if (typeof o === 'string') return o === '$null' ? null : o
    const d = this.obj(o)
    return d && typeof d['NS.string'] === 'string' ? (d['NS.string'] as string) : null
  }
  bytes(v: PlistValue | undefined): Uint8Array | null {
    const o = this.get(v)
    if (o instanceof Uint8Array) return o
    const d = this.obj(o)
    return d && d['NS.bytes'] instanceof Uint8Array ? (d['NS.bytes'] as Uint8Array) : null
  }
  array(v: PlistValue | undefined): PlistValue[] {
    const o = this.get(v)
    if (Array.isArray(o)) return o
    const d = this.obj(o)
    return d && Array.isArray(d['NS.objects']) ? (d['NS.objects'] as PlistValue[]) : []
  }
  dict(v: PlistValue | undefined): Record<string, PlistValue> {
    const d = this.obj(v)
    if (!d) return {}
    if (!Array.isArray(d['NS.keys'])) return d
    const keys = d['NS.keys'] as PlistValue[]
    const vals = d['NS.objects'] as PlistValue[]
    const out: Record<string, PlistValue> = {}
    keys.forEach((k, i) => (out[this.str(k) ?? String(i)] = vals[i]))
    return out
  }
  /** every archived object that has this key */
  withKey(key: string): Array<Record<string, PlistValue>> {
    return this.objects.filter((o): o is Record<string, PlistValue> => !!o && typeof o === 'object' && !Array.isArray(o) && !(o instanceof Uint8Array) && !(o instanceof Uid) && !(o instanceof Date) && key in o)
  }
}

/** "{12.5, 30}" / "{{0, 0}, {10, 20}}" → numbers */
export const nums = (s: string | null) => (s?.match(/-?[0-9.]+(?:e-?\d+)?/gi) ?? []).map(Number)

// ---------- protobuf (no schema) ----------

export type PbField = { f: number; w: number; v: number | Uint8Array }

function varint(b: Uint8Array, i: number): [number, number] {
  let r = 0
  let m = 1
  for (;;) {
    const c = b[i++]
    if (c === undefined) throw new Error('truncated')
    r += (c & 127) * m
    m *= 128
    if (c < 128) return [r, i]
  }
}

/** one message → its fields (null when the bytes aren't a message) */
export function pbParse(b: Uint8Array): PbField[] | null {
  const out: PbField[] = []
  let i = 0
  try {
    while (i < b.length) {
      let k: number
      ;[k, i] = varint(b, i)
      const f = Math.floor(k / 8)
      const w = k & 7
      if (f === 0) return null
      if (w === 0) {
        let v: number
        ;[v, i] = varint(b, i)
        out.push({ f, w, v })
      } else if (w === 1) {
        out.push({ f, w, v: b.subarray(i, i + 8) })
        i += 8
      } else if (w === 2) {
        let l: number
        ;[l, i] = varint(b, i)
        if (i + l > b.length) return null
        out.push({ f, w, v: b.subarray(i, i + l) })
        i += l
      } else if (w === 5) {
        out.push({ f, w, v: b.subarray(i, i + 4) })
        i += 4
      } else return null
    }
    return i === b.length ? out : null
  } catch {
    return null
  }
}

/** a message as { field: [values] } */
export function pbFields(b: Uint8Array | number | undefined): Map<number, Array<number | Uint8Array>> {
  const m = new Map<number, Array<number | Uint8Array>>()
  if (!(b instanceof Uint8Array)) return m
  for (const x of pbParse(b) ?? []) {
    if (!m.has(x.f)) m.set(x.f, [])
    m.get(x.f)!.push(x.v)
  }
  return m
}

/** length-prefixed messages one after the other */
export function pbRecords(b: Uint8Array): Uint8Array[] {
  const out: Uint8Array[] = []
  let i = 0
  while (i < b.length) {
    let l: number
    try {
      ;[l, i] = varint(b, i)
    } catch {
      break
    }
    out.push(b.subarray(i, i + l))
    i += l
  }
  return out
}

export const pbStr = (v: number | Uint8Array | undefined) => (v instanceof Uint8Array ? new TextDecoder().decode(v) : '')
export const pbF32 = (v: number | Uint8Array | undefined) => (v instanceof Uint8Array && v.length === 4 ? new DataView(v.buffer, v.byteOffset, 4).getFloat32(0, true) : 0)

// ---------- Apple LZ4 (bv41) ----------

function lz4Block(src: Uint8Array, size: number): Uint8Array {
  const dst = new Uint8Array(size)
  let i = 0
  let o = 0
  while (i < src.length) {
    const t = src[i++]
    let l = t >> 4
    if (l === 15) {
      let c: number
      do {
        c = src[i++]
        l += c
      } while (c === 255)
    }
    dst.set(src.subarray(i, i + l), o)
    i += l
    o += l
    if (i >= src.length) break
    const off = src[i] | (src[i + 1] << 8)
    i += 2
    let m = t & 15
    if (m === 15) {
      let c: number
      do {
        c = src[i++]
        m += c
      } while (c === 255)
    }
    m += 4
    for (let k = 0; k < m; k++) dst[o + k] = dst[o - off + k]
    o += m
  }
  return dst.subarray(0, o)
}

export function bv41(b: Uint8Array): Uint8Array {
  const parts: Uint8Array[] = []
  const dv = new DataView(b.buffer, b.byteOffset, b.byteLength)
  let i = 0
  while (i + 4 <= b.length) {
    const tag = String.fromCharCode(b[i], b[i + 1], b[i + 2], b[i + 3])
    if (tag === 'bv4$') break
    if (tag === 'bv41') {
      const us = dv.getUint32(i + 4, true)
      const cs = dv.getUint32(i + 8, true)
      parts.push(lz4Block(b.subarray(i + 12, i + 12 + cs), us))
      i += 12 + cs
    } else if (tag === 'bv4-') {
      const us = dv.getUint32(i + 4, true)
      parts.push(b.subarray(i + 8, i + 8 + us))
      i += 8 + us
    } else throw new Error('Unknown compressed block')
  }
  const out = new Uint8Array(parts.reduce((n, p) => n + p.length, 0))
  let o = 0
  for (const p of parts) {
    out.set(p, o)
    o += p.length
  }
  return out
}

// ---------- GoodNotes "tpl" blobs ----------

type TplType = 'v' | 'u' | 'f' | { k: 'A' | 'S'; items: TplType[] }
export type TplValue = number | TplValue[]

/** "tpl\0" + size + signature like "vuA(v)A(S(uu))" + values (v = u16, u / f = 32-bit float, A = count + items, S = struct) */
export function tpl(u: Uint8Array): { sig: string; vals: TplValue[] } {
  if (u[0] !== 0x74 || u[1] !== 0x70 || u[2] !== 0x6c) throw new Error('Not a tpl blob')
  const dv = new DataView(u.buffer, u.byteOffset, u.byteLength)
  let z = 8
  while (u[z] !== 0) z++
  const sig = new TextDecoder().decode(u.subarray(8, z))
  let i = z + 1
  let j = 0
  const ptype = (): TplType => {
    const c = sig[j]
    if (c === 'v' || c === 'u' || c === 'f') {
      j++
      return c
    }
    if (c === 'A' || c === 'S') {
      j += 2
      const items: TplType[] = []
      while (sig[j] !== ')') items.push(ptype())
      j++
      return { k: c, items }
    }
    throw new Error('Unknown tpl type ' + c)
  }
  const types: TplType[] = []
  while (j < sig.length) types.push(ptype())
  const read = (t: TplType): TplValue => {
    if (t === 'v') {
      const v = dv.getUint16(i, true)
      i += 2
      return v
    }
    if (t === 'u' || t === 'f') {
      const v = dv.getFloat32(i, true)
      i += 4
      return v
    }
    if (t.k === 'S') return t.items.map(read)
    const n = dv.getUint32(i, true)
    i += 4
    const out: TplValue[] = []
    for (let k = 0; k < n; k++) out.push(t.items.length === 1 ? read(t.items[0]) : t.items.map(read))
    return out
  }
  return { sig, vals: types.map(read) }
}

/** plain text from RTF (GoodNotes text boxes): paragraphs, tabs, bullets, unicode; tables of fonts / colours / lists skipped */
export function rtfText(rtf: string): string {
  const skipDest = new Set(['fonttbl', 'colortbl', 'expandedcolortbl', 'stylesheet', 'info', 'listtable', 'listoverridetable', 'pict', 'header', 'footer'])
  const cp1252: Record<number, string> = { 0x95: '•', 0x96: '–', 0x97: '—', 0x91: '‘', 0x92: '’', 0x93: '“', 0x94: '”', 0x85: '…' }
  let out = ''
  // per group: skipping? how many fallback characters follow \uN
  const stack: Array<{ skip: boolean; uc: number }> = []
  let st = { skip: false, uc: 1 }
  let pendingSkip = 0
  let i = 0
  const emit = (t: string) => {
    if (pendingSkip > 0) {
      pendingSkip--
      return
    }
    if (!st.skip) out += t
  }
  while (i < rtf.length) {
    const c = rtf[i]
    if (c === '{') {
      stack.push(st)
      st = { ...st }
      i++
      // a destination group: {\* ...} or {\fonttbl ...}
      const m = /^\\(\*|[a-z]+)/i.exec(rtf.slice(i, i + 24))
      if (m && (m[1] === '*' || skipDest.has(m[1]))) st.skip = true
      continue
    }
    if (c === '}') {
      st = stack.pop() ?? { skip: false, uc: 1 }
      i++
      continue
    }
    if (c === '\\') {
      const n = rtf[i + 1]
      if (n === '\\' || n === '{' || n === '}') {
        emit(n)
        i += 2
        continue
      }
      if (n === '\n' || n === '\r') {
        emit('\n')
        i += 2
        continue
      }
      if (n === "'") {
        const code = parseInt(rtf.slice(i + 2, i + 4), 16)
        emit(cp1252[code] ?? String.fromCharCode(code))
        i += 4
        continue
      }
      const m = /^\\([a-z]+)(-?\d+)? ?/i.exec(rtf.slice(i, i + 40))
      if (!m) {
        i += 2
        continue
      }
      i += m[0].length
      const word = m[1]
      const num = m[2] !== undefined ? Number(m[2]) : undefined
      if (word === 'par' || word === 'line') emit('\n')
      else if (word === 'tab') emit('\t')
      else if (word === 'uc') st.uc = num ?? 1
      else if (word === 'u' && num !== undefined) {
        if (!st.skip) out += String.fromCharCode((num + 65536) % 65536)
        pendingSkip = st.uc
      } else if (word === 'listtext') {
        /* the bullet in front of a list item: keep it (it follows as \'95) */
      }
      continue
    }
    if (c === '\n' || c === '\r') {
      i++
      continue
    }
    emit(c)
    i++
  }
  return out
    .split('\n')
    .map((l) => l.replace(/\s+$/, ''))
    .join('\n')
    .replace(/\n{3,}/g, '\n\n')
    .trim()
}
