import 'fake-indexeddb/auto'
import { expect, it } from 'vitest'
import { zipSync } from 'fflate'

const b = new Uint8Array([1])
const zip = (o: Record<string, Uint8Array>, name = 'Folder.zip') => new File([zipSync(o) as BlobPart], name)

it('a zip from Google Drive: the files in it, in order; decks and other files are told apart', async () => {
  const { filesInZip } = await import('./nativeShell')
  const files = await filesInZip(zip({ 'Med/Word 10.pdf': b, 'Med/Word 2.pdf': b, 'Med/.DS_Store': b, '__MACOSX/Med/._Word 2.pdf': b, 'Med/x.exe': b }))
  expect(files?.map((f) => [f.name, f.file().type])).toEqual([['Word 2.pdf', 'application/pdf'], ['Word 10.pdf', 'application/pdf']])
  expect((await filesInZip(zip({ 'collection.anki21b': b, media: b }, 'Deck.zip')))?.map((f) => f.name)).toEqual(['Deck.apkg'])
  expect(await filesInZip(zip({ 'A.orbit': b }))).toBeNull()
  expect(await filesInZip(new File(['x'], 'a.pdf'))).toBeNull()
  await expect(filesInZip(zip({ 'x.exe': b }))).rejects.toThrow('Nothing in this zip')
  // (the folder itself isn't locked, the file in it is)
  const locked = zipSync({ 'f/': new Uint8Array(), 'f/a.pdf': b }, { level: 0 })
  const last = locked.lastIndexOf(0x02, locked.length - 23)
  let at = -1
  for (let i = 0; i < last; i++) if (locked[i] === 0x50 && locked[i + 1] === 0x4b && locked[i + 2] === 1 && locked[i + 3] === 2) at = i
  locked[at + 8] |= 1
  await expect(filesInZip(new File([locked as BlobPart], 'x.zip'))).rejects.toThrow('password')
})
