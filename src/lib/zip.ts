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

/** is any file in it encrypted? (the list at the zip's end: bit 0 of each file's flags) */
function locked(b: Uint8Array): boolean {
  const v = new DataView(b.buffer, b.byteOffset, b.byteLength)
  let end = b.length - 22
  while (end >= 0 && end > b.length - 66000 && v.getUint32(end, true) !== 0x06054b50) end--
  if (end < 0 || v.getUint32(end, true) !== 0x06054b50) return false
  let at = v.getUint32(end + 16, true)
  while (at + 46 <= b.length && v.getUint32(at, true) === 0x02014b50) {
    if (v.getUint16(at + 8, true) & 1) return true
    at += 46 + v.getUint16(at + 28, true) + v.getUint16(at + 30, true) + v.getUint16(at + 32, true)
  }
  return false
}

export async function lookInZip(bytes: Uint8Array): Promise<ZipLook> {
  const { unzipSync } = await import('fflate')
  if (locked(bytes)) throw new Error('This zip has a password. Open it in Files first, then import what’s inside')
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
