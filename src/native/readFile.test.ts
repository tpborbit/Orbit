// Files picked on the iPad: any name can be read, and one failed read isn't the end of an import.
import { expect, it, vi } from 'vitest'
vi.mock('@capacitor/core', () => ({
  Capacitor: { isNativePlatform: () => false, getPlatform: () => 'web', convertFileSrc: (p: string) => `capacitor://localhost${p.replace('file://', '').replace(/^/, '/_capacitor_file_')}` },
  registerPlugin: () => ({}),
}))
const { fileAddress, plainName, readNativeFile } = await import('./index')

it('a name with # ? % or Thai letters reaches the iPad whole', () => {
  for (const name of ['Lecture #3.pdf', 'Why?.pdf', '50% dose.pdf', 'เภสัชวิทยา บทที่ 1.pdf', 'a+b & c.pdf']) {
    const u = new URL(fileAddress(`/var/mobile/OrbitImport/${name}`))
    expect(decodeURIComponent(u.pathname)).toBe(`/_capacitor_file_/var/mobile/OrbitImport/${name}`)
  }
  // an address that's encoded already stays as it is
  expect(fileAddress('file:///var/A%20%23.pdf')).toBe('capacitor://localhost/_capacitor_file_/var/A%20%23.pdf')
})

it('tries again after a failed and an empty read', async () => {
  const answers = [() => Promise.reject(new TypeError('Load failed')), async () => new Response(''), async () => new Response('pdf')]
  vi.stubGlobal('fetch', () => answers.shift()!())
  expect(await (await readNativeFile('/a.pdf')).text()).toBe('pdf')
})

it('a file named with a % keeps its name (it used to be refused)', () => {
  expect(plainName('50% dextrose.pdf')).toBe('50% dextrose.pdf')
  expect(plainName('Lecture%20%233.pdf')).toBe('Lecture #3.pdf')
})
