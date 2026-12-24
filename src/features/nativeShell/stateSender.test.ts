import { describe, expect, it } from 'vitest'
import { StateSender, memo } from './stateSender'

type S = Record<string, unknown>
/** the iPad's side (ShellState.take in ShellCore.swift): the changes put into the state it has */
function take(have: S, json: string | null): S {
  if (!json) return have
  const d = JSON.parse(json) as S
  const out: S = d.partial ? { ...have } : {}
  for (const [k, v] of Object.entries(d)) {
    if (k === 'partial') continue
    const list = k.endsWith('Put') ? k.slice(0, -3) : ''
    if (!list) out[k] = v
    else {
      const by = new Map((v as { id: string }[]).map((x) => [x.id, x]))
      out[list] = (have[list] as { id: string }[]).map((x) => by.get(x.id) ?? x)
    }
  }
  return out
}
const plain = (s: S) => JSON.parse(JSON.stringify(s)) as S

describe('what the iPad is sent', () => {
  const docs = Array.from({ length: 5 }, (_, i) => ({ id: `d${i}`, title: `N${i}`, pageIds: ['a', 'b'] }))
  const base: S = { theme: { dark: false }, route: '/', docs, cards: [], open: ['d1'], note: undefined }

  it('sends everything first, then nothing while nothing changes', () => {
    const s = new StateSender()
    expect(JSON.parse(s.whole(base))).toEqual(plain(base))
    expect(s.changes({ ...base })).toBeNull()
    // made again, but the same: still nothing
    expect(s.changes(plain(base))).toBeNull()
  })

  it('sends only the part that changed', () => {
    const s = new StateSender()
    s.whole(base)
    expect(JSON.parse(s.changes({ ...base, route: '/tasks' })!)).toEqual({ partial: true, route: '/tasks' })
  })

  it('sends only the notebook that changed', () => {
    const s = new StateSender()
    s.whole(base)
    const next = docs.map((d) => (d.id === 'd3' ? { ...d, title: 'New' } : { ...d }))
    expect(JSON.parse(s.changes({ ...base, docs: next })!)).toEqual({ partial: true, docsPut: [next[3]] })
  })

  it('sends the whole list when something is added, removed or moved', () => {
    const s = new StateSender()
    s.whole(base)
    for (const list of [[...docs, { id: 'x', title: 'X', pageIds: [] }], docs.slice(1), [...docs].reverse(), []]) {
      expect(JSON.parse(s.changes({ ...base, docs: list })!)).toEqual({ partial: true, docs: list })
    }
  })

  it('sends everything again after forget', () => {
    const s = new StateSender()
    s.whole(base)
    s.forget()
    expect(JSON.parse(s.changes(base)!)).toEqual({ partial: true, ...plain(base) })
  })

  it('whatever happens, the iPad ends with the same state', () => {
    const s = new StateSender()
    let seed = 5
    const rnd = (n: number) => (seed = (seed * 16807) % 2147483647) % n
    let now: S = base
    let ipad = take({}, s.whole(now))
    for (let i = 0; i < 400; i++) {
      const list = [...(now.docs as { id: string; title: string; pageIds: string[] }[])]
      const k = rnd(6)
      if (k === 0) now = { ...now, route: `/r${rnd(3)}` }
      else if (k === 1) now = { ...now, open: [`d${rnd(3)}`] }
      else if (k === 2) now = { ...now, docs: [...list, { id: `n${i}`, title: '', pageIds: [] }] }
      else if (k === 3) now = { ...now, docs: list.filter((_, j) => j !== rnd(list.length || 1)) }
      else if (k === 4) now = { ...now, docs: list.map((d) => (rnd(3) ? d : { ...d, title: `t${i}` })) }
      else now = { ...now, theme: { dark: !!rnd(2) } }
      if (rnd(3)) ipad = take(ipad, s.changes(now))
    }
    expect(take(ipad, s.changes(now))).toEqual(plain(now))
  })
})

describe('memo', () => {
  it('makes it again only when something it comes from changed', () => {
    const once = memo<number[]>()
    let n = 0
    const make = () => [++n]
    const a = [1]
    const first = once([a, 'x'], make)
    expect(once([a, 'x'], make)).toBe(first)
    expect(once([[1], 'x'], make)).not.toBe(first)
    expect(n).toBe(2)
  })
})
