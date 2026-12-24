/**
 * What the iPad's native screens are sent. The whole state (every notebook, 3,000 flashcards, the fonts' files,
 * the pets' pictures…) used to go across for every small change, a sync that started or a page turned: the web app
 * wrote it as text, the iPad read it back and drew its pages again. Now the iPad gets only the parts that changed
 * (OrbitShell.update in ShellCore.swift puts them into the state it has).
 */

/** the same answer while everything it was made from is the same (compared with ===) */
export function memo<T>() {
  let had = false
  let deps: unknown[] = []
  let value: T
  return (now: unknown[], make: () => T): T => {
    if (had && deps.length === now.length && now.every((d, i) => Object.is(d, deps[i]))) return value
    value = make()
    deps = now
    had = true
    return value
  }
}

/** long lists of things with an id: only the changed ones are sent ("docsPut"), while the list itself is the same */
const LISTS = ['docs', 'cards'] as const
const isList = (k: string): k is (typeof LISTS)[number] => (LISTS as readonly string[]).includes(k)

type Item = { id: string }

export class StateSender {
  /** each part as it was last sent */
  private text = new Map<string, string>()
  /** the very object it was made from: not written out again while it's the same one (parts are never changed in place) */
  private made = new Map<string, unknown>()
  private lists = new Map<string, { ids: string[]; items: string[] }>()

  /** forget what was sent: the next one is whole again (the iPad said it missed something) */
  forget() {
    this.text.clear()
    this.made.clear()
    this.lists.clear()
  }

  /** everything */
  whole(state: Record<string, unknown>): string {
    this.forget()
    return this.write(state, false) ?? '{}'
  }

  /** only what changed since the last one, or null when nothing did */
  changes(state: Record<string, unknown>): string | null {
    return this.write(state, true)
  }

  private write(state: Record<string, unknown>, partial: boolean): string | null {
    const out: string[] = []
    for (const [k, v] of Object.entries(state)) {
      if (v === undefined) continue
      if (v !== null && typeof v === 'object' && this.made.get(k) === v) continue
      this.made.set(k, v)
      if (isList(k)) {
        const part = this.list(k, v as Item[])
        if (part) out.push(part)
        continue
      }
      const s = JSON.stringify(v)
      if (s === undefined || this.text.get(k) === s) continue
      this.text.set(k, s)
      out.push(`${JSON.stringify(k)}:${s}`)
    }
    if (partial && !out.length) return null
    return `{${partial ? ['"partial":true', ...out].join(',') : out.join(',')}}`
  }

  private list(k: string, v: Item[]): string | null {
    const before = this.lists.get(k)
    const now = { ids: v.map((x) => x.id), items: v.map((x) => JSON.stringify(x)) }
    this.lists.set(k, now)
    const same = before && before.ids.length === now.ids.length && now.ids.every((id, i) => id === before.ids[i])
    // added, removed or in another order: the whole list
    if (!same) return `"${k}":[${now.items.join(',')}]`
    const changed = now.items.filter((s, i) => s !== before.items[i])
    return changed.length ? `"${k}Put":[${changed.join(',')}]` : null
  }
}
