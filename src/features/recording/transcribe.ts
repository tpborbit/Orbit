/* Recordings into text (on the iPad): run after a recording stops, kept with the recording, searchable. */
import { db } from '../../db/db'
import type { Recording } from '../../db/types'
import { OrbitNative, isNativeApp } from '../../native'

const LANG_KEY = 'orbit-transcribe-lang'
/** the language recordings are written out in ('' = the iPad's language) */
export const transcribeLang = () => localStorage.getItem(LANG_KEY) ?? ''
export const setTranscribeLang = (l: string) => localStorage.setItem(LANG_KEY, l)

function b64(b: Uint8Array): string {
  let s = ''
  for (let i = 0; i < b.length; i += 0x8000) s += String.fromCharCode(...b.subarray(i, i + 0x8000))
  return btoa(s)
}

let queue: Promise<unknown> = Promise.resolve()
/** writes out a recording (one at a time); `then` runs after it (to tell the editor) */
export function transcribe(r: Recording, then?: () => void) {
  if (!isNativeApp) return
  queue = queue.then(async () => {
    const f = await db.files.get(r.fileId)
    if (!f?.blob) return
    await db.recordings.update(r.id, { transcriptState: 'working' })
    then?.()
    try {
      const data = b64(new Uint8Array(await f.blob.arrayBuffer()))
      const out = await OrbitNative.transcribe({ data, type: f.type || 'audio/mp4', lang: transcribeLang() })
      await db.recordings.update(r.id, { transcript: out.lines, transcriptState: 'done', transcriptLang: out.lang })
    } catch {
      await db.recordings.update(r.id, { transcriptState: 'failed' })
    }
    then?.()
  })
}
