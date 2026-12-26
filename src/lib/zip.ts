/**
 * Zips people bring in (a folder from Google Drive, a set of decks): looked through first, then taken out one file at a
 * time, so a big one never lies unpacked in memory as a whole.
 */
const MAX = 500 * 1024 * 1024

export interface ZipLook {
  /** every file in it (without the hidden ones a Mac adds), in reading order */
  names: string[]
  read: (path: string) => Uint8Array
}

export async function lookInZip(bytes: Uint8Array): Promise<ZipLook> {
  const { unzipSync } = await import('fflate')
  // (the first file's flags: bit 0 = encrypted)
  if (bytes[0] === 0x50 && bytes[1] === 0x4b && bytes[2] === 3 && bytes[6] & 1) throw new Error('This zip has a password. Open it in Files first, then import what’s inside')
  const names: string[] = []
  const big = new Set<string>()
  unzipSync(bytes, {
    filter: (f) => {
      const own = f.name.split('/').pop() ?? ''
      if (own && !own.startsWith('.') && !f.name.startsWith('__MACOSX')) names.push(f.name)
      if (f.originalSize > MAX) big.add(f.name)
      return false
    },
  })
  names.sort((a, b) => a.localeCompare(b, undefined, { numeric: true }))
  return {
    names,
    read: (path) => {
      if (big.has(path)) throw new Error('This file is too big')
      return unzipSync(bytes, { filter: (f) => f.name === path })[path]
    },
  }
}
export const ownName = (path: string) => path.split('/').pop() ?? path
