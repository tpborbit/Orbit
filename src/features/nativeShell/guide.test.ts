import { existsSync, readdirSync, readFileSync } from 'node:fs'
import { describe, expect, it } from 'vitest'

// the full tour's words and pictures (read by Shell/ShellGuide.swift)
const dir = 'native/orbit-native/ios/Sources/OrbitNativePlugin/'
const guide = JSON.parse(readFileSync(`${dir}Guide/guide.json`, 'utf8')) as {
  chapters: { id: string; title: string; symbol: string; intro: string; items: { id: string; title: string; how: string; go?: string; picture?: string }[] }[]
}
const items = guide.chapters.flatMap((c) => c.items)

describe('the full tour', () => {
  it('has something to say in every chapter, once', () => {
    for (const c of guide.chapters) expect(c.title && c.symbol && c.intro && c.items.length, c.id).toBeTruthy()
    for (const i of items) expect(i.title && i.how, i.id).toBeTruthy()
    expect(new Set(items.map((i) => i.id)).size).toBe(items.length)
  })
  it('has every picture, and no picture nobody uses', () => {
    const used = new Set(items.flatMap((i) => (i.picture ? [i.picture] : [])))
    for (const p of used) expect(existsSync(`${dir}Guide/${p}`), p).toBe(true)
    expect(readdirSync(`${dir}Guide`).filter((f) => f.endsWith('.jpg') && !used.has(f))).toEqual([])
  })
  it('only leads to places that exist', () => {
    const core = readFileSync(`${dir}Shell/ShellCore.swift`, 'utf8')
    const settings = readFileSync(`${dir}Shell/ShellSettings.swift`, 'utf8')
    const places = [...core.matchAll(/"(\/[a-z]*)": Shell/g)].map((m) => m[1]).concat('/documents')
    for (const go of new Set(items.flatMap((i) => (i.go ? [i.go] : []))))
      expect(go.startsWith('settings:') ? settings.includes(`Page(id: "${go.slice(9)}"`) : places.includes(go), go).toBe(true)
  })
})
