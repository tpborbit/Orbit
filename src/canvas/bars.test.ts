// The bars as they come, and what you chose yourself stays.
import { beforeEach, expect, it, vi } from 'vitest'
const kept = new Map<string, string>()
vi.stubGlobal('localStorage', { getItem: (k: string) => kept.get(k) ?? null, setItem: (k: string, v: string) => void kept.set(k, v), removeItem: (k: string) => void kept.delete(k) })
const { loadToolOptions } = await import('./store')
const save = (o: object) => kept.set('orbit-tool-options', JSON.stringify(o))
beforeEach(() => kept.clear())

it('a new device has the Paper bars', () => {
  expect(loadToolOptions()).toMatchObject({ toolbarColor: 'theme', headerColor: 'theme:pDark', tabMode: 'paper', barStyle: 'paper' })
})
it('someone who never touched them gets them too', () => {
  save({ barStyle: '', toolbarColor: '', penType: 'pen' })
  expect(loadToolOptions()).toMatchObject({ tabMode: 'paper', penType: 'pen' })
})
it('Clear, and your own, stay', () => {
  save({ barStyle: 'auto', toolbarColor: '' })
  expect(loadToolOptions()).toMatchObject({ toolbarColor: '', headerColor: '', tabMode: '' })
  save({ barStyle: 'own', toolbarColor: '#112233' })
  expect(loadToolOptions()).toMatchObject({ toolbarColor: '#112233', headerColor: '', barStyle: 'own' })
})
