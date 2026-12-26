/* Android "Share" / "Open with" → Orbit (installed app). The service worker keeps what was shared
 * in the 'orbit-share' cache and opens #/shared; this screen takes it:
 *  - a PDF → the Import PDF dialog (same as importing from Files)
 *  - a link / text → a new typed note */
import { useEffect, useRef } from 'react'
import { useNavigate, useSearchParams } from 'react-router-dom'
import { toast } from '../../components/glass'
import { createNote } from '../notes/NotesView'
import { appendImageHtml } from '../notes/noteNodes'
import { storeImage } from '../../lib/files'
import { isImageFile, useIncoming } from './incoming'

const BOX = 'orbit-share'

export interface Shared {
  title: string
  text: string
  url: string
  files: File[]
}

/** what was shared (and forget it, so it's only used once) */
export async function takeShared(): Promise<Shared | null> {
  if (!('caches' in window)) return null
  const box = await caches.open(BOX)
  const meta = await box.match('./__share/meta')
  if (!meta) return null
  const m = (await meta.json()) as { title?: string; text?: string; url?: string; files?: number }
  const files: File[] = []
  for (let i = 0; i < (m.files ?? 0); i++) {
    const r = await box.match('./__share/file-' + i)
    if (!r) continue
    const name = decodeURIComponent(r.headers.get('x-name') ?? 'Shared file')
    files.push(new File([await r.blob()], name, { type: r.headers.get('content-type') ?? '' }))
  }
  await caches.delete(BOX)
  return { title: m.title ?? '', text: m.text ?? '', url: m.url ?? '', files }
}

/** shared files waiting for the Notebooks screen to open its import dialog */
let pendingFiles: File[] = []
export function setSharedPdf(f: File) {
  pendingFiles = [f]
}
export function setSharedFiles(fs: File[]) {
  pendingFiles = fs
}
export function takeSharedFiles(): File[] {
  const f = pendingFiles
  pendingFiles = []
  return f
}

/** a picture saved as a new typed note (the old behaviour, still offered) */
export async function pictureToNote(f: File) {
  try {
    const img = await storeImage(f)
    const title = f.name.replace(/\.[^.]+$/, '') || 'Picture'
    const n = await createNote({ title, html: appendImageHtml(`<h1>${esc(title)}</h1>`, img.id) })
    toast('Picture saved to a new note', 'success')
    location.hash = `#/documents?tab=notes&note=${n.id}`
  } catch (e) {
    toast(e instanceof Error ? e.message : 'Couldn’t open that picture.', 'error')
  }
}
export function takeSharedPdf(): File | null {
  return takeSharedFiles()[0] ?? null
}

/**
 * iPad app: a file opened in Orbit from Files, Mail or the Share menu.
 * A PDF opens the import dialog; a picture becomes a new typed note.
 */
export async function openSharedFile(f: File) {
  // the iPad's native layout: it asks where the file goes (the web dialog would sit hidden under it)
  const { useNativeShell, takeIncoming, nativeShellAvailable, nativeShellEnabled } = await import('../nativeShell/nativeShell')
  if (useNativeShell.getState().active) return takeIncoming(f)
  // a file from another app often starts Orbit: it arrives before the iPad's library is up, and the web
  // dialog it fell back to sat hidden under it (nothing seemed to happen). Wait for the library (up to 20 s).
  if (nativeShellAvailable() && nativeShellEnabled()) {
    const up = await new Promise<boolean>((res) => {
      const t = setTimeout(() => {
        stop()
        res(useNativeShell.getState().active)
      }, 20_000)
      const stop = useNativeShell.subscribe((st) => {
        if (st.active) {
          clearTimeout(t)
          stop()
          res(true)
        }
      })
    })
    if (up) return takeIncoming(f)
  }
  // an Anki deck: the flashcards import (preview first)
  if (/\.(apkg|colpkg)$/i.test(f.name)) {
    const { useCardsImport } = await import('../cards/CardsImportDialog')
    useCardsImport.getState().show(f)
    return
  }
  // ask where it goes: into the open notebook (before / after this page, at the end) or a new document
  // an Orbit file (….orbit, or ….orbit.pdf; chat apps may rename it, so its first bytes count too): straight back in, fully editable
  const of = await import('../../import/orbitFile')
  if (await of.mayBeOrbitFile(f)) {
    const bundle = await of.readOrbitBundle(f).catch(() => null)
    if (bundle) {
      const doc = await of.importOrbitBundle(bundle)
      toast(`Opened “${doc.title}” from the Samut file — fully editable`, 'success')
      location.hash = `#/doc/${doc.id}`
      return
    }
  }
  if (isPdf(f) || isImageFile(f)) return useIncoming.getState().show(f)
  // Word / PowerPoint opened with Orbit: the import dialog (it's made into a PDF there)
  const office = await import('../../import/office')
  if (office.isOfficeFile(f)) {
    // made into a PDF first, then asked like any PDF ("Import to Orbit": into the open notebook or a new
    // document) — also while a notebook is open in the iPad editor, where the library's dialog can't be seen
    toast(`Opening “${f.name}”…`, 'info')
    try {
      useIncoming.getState().show(await office.officeToPdf(f))
    } catch (e) {
      toast(e instanceof Error ? e.message : 'Couldn’t open that file.', 'error')
    }
    return
  }
  const nb = await import('../../import/notebookImport')
  if (nb.isForeignNotebook(f)) {
    // a Notability / GoodNotes notebook opened with Orbit: it becomes a new notebook in the library
    toast('Importing notebook…', 'info')
    try {
      const { currentLibraryFolder } = await import('../folders/folders')
      const doc = await nb.importForeignNotebook(f, currentLibraryFolder() || undefined)
      toast(`Imported “${doc.title}” (${doc.pages.length} page${doc.pages.length === 1 ? '' : 's'})`, 'success')
      location.hash = `#/doc/${doc.id}`
    } catch (e) {
      toast(e instanceof Error ? e.message : 'Couldn’t import that notebook.', 'error')
    }
    return
  }
  toast('Samut can open PDFs, pictures, Notability and GoodNotes files. This file type isn’t supported yet.', 'error')
}

const isPdf = (f: File) => f.type === 'application/pdf' || /\.pdf$/i.test(f.name)
const esc = (s: string) => s.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;')

/** links often arrive inside `text` (Android apps rarely fill `url`) */
function splitLink(s: Shared): { url: string; text: string } {
  if (s.url) return { url: s.url, text: s.text }
  const m = s.text.match(/https?:\/\/\S+/)
  return m ? { url: m[0], text: s.text.replace(m[0], '').trim() } : { url: '', text: s.text }
}

export function SharedPage() {
  const nav = useNavigate()
  const [params] = useSearchParams()
  const done = useRef(false)
  useEffect(() => {
    if (done.current) return
    done.current = true
    void (async () => {
      if (params.get('error')) {
        toast('Couldn’t open what was shared. Try again, or import it from Notebooks.', 'error')
        return nav('/documents', { replace: true })
      }
      const s = await takeShared().catch(() => null)
      if (!s) return nav('/', { replace: true })
      const usable = s.files.filter((f) => isPdf(f) || isImageFile(f))
      if (usable.length) {
        // all of them, one question
        useIncoming.getState().showMany(usable)
        return nav('/documents', { replace: true })
      }
      if (s.files.length) {
        toast('Samut can open shared PDFs and links. This file type isn’t supported yet.', 'error')
        return nav('/documents', { replace: true })
      }
      const { url, text } = splitLink(s)
      if (!url && !text && !s.title) return nav('/', { replace: true })
      let title = s.title.trim()
      if (!title && url) {
        try {
          title = new URL(url).hostname.replace(/^www\./, '')
        } catch {
          title = url
        }
      }
      if (!title) title = text.split('\n')[0].slice(0, 80)
      const rest = text && text !== title ? text : ''
      const html =
        `<h1>${esc(title)}</h1>` +
        (url ? `<p><a href="${esc(url)}">${esc(url)}</a></p>` : '') +
        rest
          .split('\n')
          .filter((l) => l.trim())
          .map((l) => `<p>${esc(l)}</p>`)
          .join('')
      const body = [url, rest].filter(Boolean).join('\n')
      const n = await createNote({ title, body, html })
      toast('Saved to Notes', 'success')
      nav(`/documents?tab=notes&note=${n.id}`, { replace: true })
    })()
  }, [nav, params])
  return <div className="flex h-[60vh] items-center justify-center text-[15px] text-[var(--text-2)]">Opening…</div>
}
