/* Pickers the native editor borrows from the web app (photos, files, stickers, task / project /
 * goal / note / document cards, PDF pages, widgets). The native editor steps aside while one is
 * open; what's picked is stored like the classic editor's and handed back to it. */
import { useEffect, useMemo, useRef, useState } from 'react'
import { useLiveQuery } from 'dexie-react-hooks'
import { db } from '../../db/db'
import type { CanvasObject } from '../../db/types'
import { makeObject } from '../../canvas/store'
import { DEFAULT_SIZES } from '../../canvas/nodes'
import { PhotoPanel } from '../../canvas/PhotoPanel'
import { StickerPanel } from '../stickers/StickerPanel'
import { PickerDialog, type PickerItem } from '../../components/Picker'
import { pickFile, storeImage } from '../../lib/files'
import { photoPanelAvailable } from '../../native'
import { createProject } from '../../db/repo'
import { useTaskDialog } from '../tasks/TaskDialog'
import { newId, nowIso } from '../../lib/util'
import { toast } from '../../components/glass'

export interface NativeRequest {
  /** image | sticker | task | project | goal | note | document | pdfPage | calendar | focus | habits */
  kind: string
  /** the page (ownerId) and the point (page units) to put it at */
  ownerId: string
  x: number
  y: number
  /** page width, to keep pictures a sensible size */
  pageWidth: number
}

type RefKind = 'task' | 'project' | 'goal' | 'note' | 'document'

export function NativePicker({ req, onDone }: { req: NativeRequest; onDone: (objs: CanvasObject[]) => void }) {
  const [refKind, setRefKind] = useState<RefKind | 'pdfDoc' | 'pdfPage' | null>(null)
  const [pdfDoc, setPdfDoc] = useState<string | null>(null)
  const [photos, setPhotos] = useState(false)
  const [stickers, setStickers] = useState(false)
  const done = useRef(false)
  const finish = (objs: CanvasObject[]) => {
    if (done.current) return
    done.current = true
    onDone(objs)
  }
  const z = Date.now() / 1e9 // above everything on the page (the native editor renumbers nothing)
  const at = (w: number, h: number) => ({ x: req.x - w / 2, y: req.y - h / 2, width: w, height: h })

  const image = async (file: File) => {
    try {
      const img = await storeImage(file)
      const k = Math.min(1, (req.pageWidth * 0.6) / img.width)
      finish([makeObject('image', req.ownerId, z, at(img.width * k, img.height * k), { fileId: img.id, naturalWidth: img.width, naturalHeight: img.height })])
    } catch (e) {
      toast((e as Error).message, 'error')
      finish([])
    }
  }

  useEffect(() => {
    const k = req.kind
    if (k === 'image') {
      if (photoPanelAvailable()) setPhotos(true)
      else void pickFile('image/*').then((f) => (f[0] ? image(f[0]) : finish([])))
    } else if (k === 'sticker') setStickers(true)
    else if (k === 'calendar' || k === 'focus' || k === 'habits') {
      const sz = DEFAULT_SIZES[k]!
      finish([makeObject(k, req.ownerId, z, at(sz.width, sz.height), {})])
    } else if (k === 'pdfPage') setRefKind('pdfDoc')
    else setRefKind(k as RefKind)
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [])

  const tasks = useLiveQuery(() => db.tasks.toArray(), []) ?? []
  const projects = useLiveQuery(() => db.projects.toArray(), []) ?? []
  const goals = useLiveQuery(() => db.goals.toArray(), []) ?? []
  const notes = useLiveQuery(() => db.notes.toArray(), []) ?? []
  const docs = useLiveQuery(() => db.documents.toArray(), []) ?? []
  const items: PickerItem[] = useMemo(() => {
    switch (refKind) {
      case 'task':
        return tasks
          .filter((t) => t.status !== 'cancelled')
          .sort((a, b) => (a.status === 'done' ? 1 : 0) - (b.status === 'done' ? 1 : 0) || b.updatedAt.localeCompare(a.updatedAt))
          .map((t) => ({ id: t.id, title: t.title, subtitle: [t.status === 'done' ? 'Done' : null, t.dueDate ? `Due ${t.dueDate}` : null].filter(Boolean).join(' · ') }))
      case 'project':
        return projects.map((p) => ({ id: p.id, title: `${p.icon} ${p.name}`, subtitle: p.status }))
      case 'goal':
        return goals.filter((g) => !g.archived).map((g) => ({ id: g.id, title: g.title }))
      case 'note':
        return notes.map((n) => ({ id: n.id, title: n.title || 'Untitled note', subtitle: n.body.slice(0, 60) }))
      case 'document':
      case 'pdfDoc':
        return docs.map((d) => ({ id: d.id, title: d.title, subtitle: `${d.kind === 'pdf' ? 'PDF' : 'Notebook'} · ${d.pages.length} pages` }))
      case 'pdfPage': {
        const d = docs.find((x) => x.id === pdfDoc)
        return (d?.pages ?? []).map((p, i) => ({ id: p.id, title: `Page ${i + 1}`, subtitle: p.source.kind === 'pdf' ? `PDF page ${p.source.index + 1}` : `${p.source.template} page` }))
      }
      default:
        return []
    }
  }, [refKind, tasks, projects, goals, notes, docs, pdfDoc])

  const placeRef = (kind: RefKind, refId: string) => {
    const sz = DEFAULT_SIZES[kind]!
    finish([makeObject(kind, req.ownerId, z, at(sz.width, sz.height), { refId })])
  }
  const openNewTask = useTaskDialog((s) => s.openNew)

  const onPick = (id: string) => {
    if (refKind === 'pdfDoc') {
      setPdfDoc(id)
      setRefKind('pdfPage')
      return
    }
    if (refKind === 'pdfPage') {
      const d = docs.find((x) => x.id === pdfDoc)
      const page = d?.pages.find((x) => x.id === id)
      if (!d || !page) return finish([])
      const width = 420
      finish([makeObject('pdfPage', req.ownerId, z, at(width, (page.height / page.width) * width), { documentId: d.id, pageId: page.id })])
      return
    }
    if (refKind) placeRef(refKind, id)
  }

  const onCreate = async (q: string) => {
    if (refKind === 'task') {
      setRefKind(null)
      openNewTask({ title: q }, (t) => placeRef('task', t.id))
    } else if (refKind === 'project') {
      const pr = await createProject({ name: q || 'New project' })
      placeRef('project', pr.id)
    } else if (refKind === 'note') {
      const now = nowIso()
      const n = { id: newId(), title: q || 'Untitled note', body: '', tags: [], taskIds: [], boardIds: [], documentIds: [], favorite: false, createdAt: now, updatedAt: now }
      await db.notes.add(n)
      placeRef('note', n.id)
    }
  }

  return (
    <div className="fixed inset-0 z-[90]" data-testid="native-picker" data-kind={req.kind}>
      <div className="absolute top-24 left-1/2 h-1 w-1" data-native-picker-anchor />
      <PhotoPanel
        open={photos}
        anchor={photos ? document.querySelector<HTMLElement>('[data-native-picker-anchor]') : null}
        onClose={() => {
          setPhotos(false)
          finish([])
        }}
        onImage={image}
      />
      <StickerPanel
        open={stickers}
        onClose={() => {
          setStickers(false)
          // onPlace runs before onClose when a sticker was chosen
          setTimeout(() => finish([]), 0)
        }}
        onPlace={(fileId, w, h, natural) => {
          const k = Math.min(1, (req.pageWidth * 0.4) / Math.max(w, 1))
          finish([makeObject('image', req.ownerId, z, at(w * k, h * k), { fileId, naturalWidth: natural.w, naturalHeight: natural.h })])
        }}
      />
      <PickerDialog
        open={!!refKind}
        title={refKind === 'pdfPage' ? 'Choose a page' : refKind === 'pdfDoc' ? 'Choose a document' : `Choose a ${refKind ?? ''}`}
        items={items}
        onPick={onPick}
        onClose={() => {
          setRefKind(null)
          finish([])
        }}
        createLabel="New"
        onCreate={refKind && ['task', 'project', 'note'].includes(refKind) ? onCreate : undefined}
        emptyText={refKind === 'goal' ? 'No goals yet — create them in Projects → Goals.' : 'Nothing here yet.'}
      />
    </div>
  )
}
