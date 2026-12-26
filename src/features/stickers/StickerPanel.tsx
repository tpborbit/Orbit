import { useEffect, useMemo, useRef, useState } from 'react'
import { useLiveQuery } from 'dexie-react-hooks'
import { ImagePlus, Search, Trash2 } from 'lucide-react'
import { db } from '../../db/db'
import { updateSettings } from '../../db/repo'
import type { Sticker } from '../../db/types'
import { GlassButton, GlassDialog, GlassSegmentedControl, confirmDialog, toast } from '../../components/glass'
import { useSettings } from '../../stores/settings'
import { pickFile, storeImage } from '../../lib/files'
import { cx, newId, nowIso } from '../../lib/util'
import { BlobImage } from '../../components/BlobImage'
import { PACKS, stickerPng, svgDataUrl, type BuiltInSticker } from './packs'

/** What the editor needs to place a sticker: a stored file and the size to show it at. */
export type PlaceSticker = (fileId: string, width: number, height: number, natural: { w: number; h: number }) => void

type Tab = 'orbit' | 'mine' | 'gifs'
const TAB_KEY = 'orbit-sticker-tab'

/** Built-in stickers are stored once and reused (no duplicate files per insert). */
const builtinFiles = new Map<string, string>()
export async function builtinFile(st: BuiltInSticker): Promise<string> {
  const known = builtinFiles.get(st.id)
  if (known && (await db.files.get(known))) return known
  const existing = await db.files.where('id').equals(`sticker-${st.id}`).first()
  if (existing) {
    builtinFiles.set(st.id, existing.id)
    return existing.id
  }
  const blob = await stickerPng(st)
  const id = `sticker-${st.id}`
  await db.files.put({ id, name: st.name, type: 'image/png', size: blob.size, blob, createdAt: nowIso() })
  builtinFiles.set(st.id, id)
  return id
}

/** Add images/GIFs to "My stickers". */
export async function addToMyStickers(files: Array<File | Blob>, source: Sticker['source'] = 'mine', name?: string) {
  const out: Sticker[] = []
  for (const f of files) {
    const img = await storeImage(f, name ?? 'sticker')
    const now = nowIso()
    const s: Sticker = { id: newId(), fileId: img.id, name: (f as File).name?.replace(/\.[a-z0-9]+$/i, '') || name || 'Sticker', animated: f.type === 'image/gif', source, createdAt: now, updatedAt: now }
    await db.stickers.add(s)
    out.push(s)
  }
  return out
}

export function StickerPanel({ open, onClose, onPlace }: { open: boolean; onClose: () => void; onPlace: PlaceSticker }) {
  const [tab, setTab] = useState<Tab>(() => {
    try {
      return (localStorage.getItem(TAB_KEY) as Tab) || 'orbit'
    } catch {
      return 'orbit'
    }
  })
  const pick = (t: Tab) => {
    setTab(t)
    try {
      localStorage.setItem(TAB_KEY, t)
    } catch {
      /* ignore */
    }
  }
  const place: PlaceSticker = (...a) => {
    onPlace(...a)
    onClose()
  }
  return (
    <GlassDialog open={open} onClose={onClose} title="Stickers & GIFs" width={640}>
      <div className="mb-3" data-testid="sticker-panel">
        <GlassSegmentedControl
          value={tab}
          onChange={pick}
          options={[
            { value: 'orbit', label: 'Samut stickers' },
            { value: 'mine', label: 'My stickers' },
            { value: 'gifs', label: 'GIFs' },
          ]}
        />
      </div>
      {tab === 'orbit' && <OrbitStickers onPlace={place} />}
      {tab === 'mine' && <MyStickers onPlace={place} />}
      {tab === 'gifs' && <GifSearch onPlace={place} />}
    </GlassDialog>
  )
}

/* ------------------------------ Built-in packs ------------------------------ */

function OrbitStickers({ onPlace }: { onPlace: PlaceSticker }) {
  const [pack, setPack] = useState(PACKS[0].id)
  const p = PACKS.find((x) => x.id === pack)!
  const [busy, setBusy] = useState(false)
  return (
    <>
      <div className="no-scrollbar mb-3 flex gap-1.5 overflow-x-auto pb-1">
        {PACKS.map((x) => (
          <button
            key={x.id}
            onClick={() => setPack(x.id)}
            aria-pressed={pack === x.id}
            className={cx('glass-control h-9 shrink-0 rounded-full border px-3.5 text-[13px] font-medium', pack === x.id ? 'border-transparent bg-[var(--accent)] text-[var(--on-accent)]' : 'hairline')}
          >
            {x.name}
          </button>
        ))}
      </div>
      <div className={cx('grid gap-2', pack === 'emoji' ? 'grid-cols-[repeat(auto-fill,minmax(56px,1fr))]' : 'grid-cols-[repeat(auto-fill,minmax(110px,1fr))]')}>
        {p.items.map((st) => (
          <button
            key={st.id}
            disabled={busy}
            aria-label={`Add sticker ${st.name}`}
            data-testid="builtin-sticker"
            onClick={async () => {
              setBusy(true)
              try {
                const id = await builtinFile(st)
                onPlace(id, st.w, st.h, { w: st.w * 2, h: st.h * 2 })
              } catch {
                toast('Couldn’t add that sticker.', 'error')
              } finally {
                setBusy(false)
              }
            }}
            className="glass-control flex aspect-square items-center justify-center rounded-[14px] p-2"
          >
            {st.emoji ? <span className="text-[34px] leading-none">{st.emoji}</span> : <img src={svgDataUrl(st.svg!)} alt="" className="max-h-full max-w-full" draggable={false} />}
          </button>
        ))}
      </div>
    </>
  )
}

/* -------------------------------- My stickers -------------------------------- */

function MyStickers({ onPlace }: { onPlace: PlaceSticker }) {
  const list = useLiveQuery(() => db.stickers.orderBy('createdAt').reverse().toArray(), []) ?? []
  const [editing, setEditing] = useState(false)
  const files = useLiveQuery(() => db.files.bulkGet(list.map((s) => s.fileId)), [list.map((s) => s.id).join()]) ?? []
  const add = async () => {
    const picked = await pickFile('image/png,image/gif,image/webp,image/jpeg,image/heic', true)
    if (!picked.length) return
    try {
      const added = await addToMyStickers(picked)
      toast(`${added.length} sticker${added.length === 1 ? '' : 's'} added`, 'success')
    } catch (e) {
      toast((e as Error).message, 'error')
    }
  }
  return (
    <>
      <div className="mb-3 flex flex-wrap items-center gap-2">
        <GlassButton variant="primary" size="sm" icon={<ImagePlus size={16} />} onClick={() => void add()} data-testid="add-my-sticker">
          Add stickers or GIFs
        </GlassButton>
        {list.length > 0 && (
          <GlassButton size="sm" variant={editing ? 'primary' : 'glass'} onClick={() => setEditing((e) => !e)}>
            {editing ? 'Done' : 'Edit'}
          </GlassButton>
        )}
        <span className="text-[12px] text-[var(--text-2)]">PNG with transparency works best. Animated GIFs play on the page.</span>
      </div>
      {!list.length ? (
        <p className="py-8 text-center text-[14px] text-[var(--text-2)]">No stickers yet. Add PNG/GIF images from Photos or Files, or save GIFs from search.</p>
      ) : (
        <div className="grid grid-cols-[repeat(auto-fill,minmax(100px,1fr))] gap-2" data-testid="my-stickers">
          {list.map((s, i) => {
            const f = files[i]
            return (
              <div key={s.id} className="relative">
                <button
                  aria-label={`Add sticker ${s.name}`}
                  data-testid="my-sticker"
                  onClick={async () => {
                    if (editing || !f) return
                    const img = new Image()
                    const url = URL.createObjectURL(f.blob)
                    img.src = url
                    await img.decode().catch(() => {})
                    URL.revokeObjectURL(url)
                    const w = img.naturalWidth || 200
                    const h = img.naturalHeight || 200
                    const k = Math.min(1, 200 / Math.max(w, h))
                    onPlace(s.fileId, w * k, h * k, { w, h })
                  }}
                  className="glass-control flex aspect-square w-full items-center justify-center overflow-hidden rounded-[14px] p-2"
                >
                  {f ? <BlobImage blob={f.blob} className="max-h-full max-w-full object-contain" /> : <span className="text-[12px] text-[var(--text-3)]">missing</span>}
                  {s.animated && <span className="absolute bottom-1 left-1 rounded bg-black/60 px-1 text-[10px] font-bold text-white">GIF</span>}
                </button>
                {editing && (
                  <button
                    aria-label={`Delete sticker ${s.name}`}
                    className="absolute -top-1.5 -right-1.5 flex h-7 w-7 items-center justify-center rounded-full bg-[var(--danger)] text-white shadow"
                    onClick={async () => {
                      if (!(await confirmDialog({ title: 'Remove this sticker?', body: 'Copies already placed on your pages stay.', confirmLabel: 'Remove', danger: true }))) return
                      await db.stickers.delete(s.id)
                      // keep the file if it's used on a page
                      const used = await db.canvasObjects.filter((o) => o.type === 'image' && (o.data as { fileId: string }).fileId === s.fileId).count()
                      if (!used) await db.files.delete(s.fileId)
                    }}
                  >
                    <Trash2 size={14} />
                  </button>
                )}
              </div>
            )
          })}
        </div>
      )}
    </>
  )
}

/* ------------------------------- GIPHY search ------------------------------- */

interface GiphyItem {
  id: string
  title: string
  images: {
    fixed_width: { url: string; width: string; height: string }
    downsized?: { url: string; width: string; height: string; size?: string }
    original: { url: string; width: string; height: string }
  }
}

function GifSearch({ onPlace }: { onPlace: PlaceSticker }) {
  const settings = useSettings()
  const key = settings.giphyKey ?? ''
  const [draftKey, setDraftKey] = useState('')
  const [kind, setKind] = useState<'gifs' | 'stickers'>('gifs')
  const [q, setQ] = useState('')
  const [results, setResults] = useState<GiphyItem[] | null>(null)
  const [state, setState] = useState<'idle' | 'loading' | 'error'>('idle')
  const [adding, setAdding] = useState<string | null>(null)
  const timer = useRef<ReturnType<typeof setTimeout>>(undefined)

  useEffect(() => {
    if (!key) return
    clearTimeout(timer.current)
    timer.current = setTimeout(async () => {
      setState('loading')
      const base = `https://api.giphy.com/v1/${kind}/${q.trim() ? 'search' : 'trending'}`
      const url = `${base}?api_key=${encodeURIComponent(key)}&limit=24&rating=g${q.trim() ? `&q=${encodeURIComponent(q.trim())}` : ''}`
      try {
        const r = await fetch(url)
        if (!r.ok) throw new Error(String(r.status))
        const j = (await r.json()) as { data: GiphyItem[] }
        setResults(j.data)
        setState('idle')
      } catch {
        setState('error')
      }
    }, 350)
    return () => clearTimeout(timer.current)
  }, [key, kind, q])

  const columns = useMemo(() => results ?? [], [results])

  if (!key)
    return (
      <div className="flex flex-col gap-3 text-[14px]" data-testid="giphy-setup">
        <p>
          GIF search uses <b>GIPHY</b>. It needs a free API key (one time):
        </p>
        <ol className="ml-5 list-decimal text-[13px] text-[var(--text-2)]">
          <li>
            Open{' '}
            <a className="text-[var(--accent-text)] underline" href="https://developers.giphy.com/dashboard/" target="_blank" rel="noopener noreferrer">
              developers.giphy.com
            </a>{' '}
            and create an app (choose “API”).
          </li>
          <li>Copy the API key and paste it here.</li>
        </ol>
        <div className="flex gap-2">
          <input className="field flex-1" placeholder="GIPHY API key" value={draftKey} onChange={(e) => setDraftKey(e.target.value)} aria-label="GIPHY API key" autoCapitalize="off" autoCorrect="off" />
          <GlassButton variant="primary" disabled={!draftKey.trim()} onClick={() => void updateSettings({ giphyKey: draftKey.trim() })} data-testid="save-giphy-key">
            Save
          </GlassButton>
        </div>
        <p className="text-[12px] text-[var(--text-3)]">You can also import your own GIFs under “My stickers” — no key needed.</p>
      </div>
    )

  return (
    <div data-testid="giphy">
      <div className="mb-3 flex flex-wrap items-center gap-2">
        <div className="relative min-w-48 flex-1">
          <Search size={16} className="absolute top-1/2 left-3 -translate-y-1/2 text-[var(--text-3)]" />
          <input className="field w-full pl-9" placeholder={`Search ${kind === 'gifs' ? 'GIFs' : 'animated stickers'}`} value={q} onChange={(e) => setQ(e.target.value)} aria-label="Search GIFs" />
        </div>
        <GlassSegmentedControl
          size="sm"
          value={kind}
          onChange={setKind}
          options={[
            { value: 'gifs', label: 'GIFs' },
            { value: 'stickers', label: 'Stickers' },
          ]}
        />
      </div>
      {state === 'error' && <p className="py-4 text-center text-[14px] text-[var(--danger)]">Couldn’t reach GIPHY. Check your connection or API key.</p>}
      {state === 'loading' && !results && <p className="py-6 text-center text-[13px] text-[var(--text-2)]">Loading…</p>}
      <div className="columns-3 gap-2 sm:columns-4">
        {columns.map((g) => (
          <button
            key={g.id}
            disabled={!!adding}
            aria-label={`Add GIF ${g.title || g.id}`}
            data-testid="giphy-result"
            className={cx('glass-control mb-2 block w-full overflow-hidden rounded-[10px]', adding === g.id && 'opacity-50')}
            onClick={async () => {
              setAdding(g.id)
              try {
                const src = g.images.downsized?.url ?? g.images.original.url
                const r = await fetch(src)
                if (!r.ok) throw new Error('download')
                const blob = await r.blob()
                const file = blob.type === 'image/gif' ? blob : new Blob([blob], { type: 'image/gif' })
                const [st] = await addToMyStickers([file], 'giphy', g.title || 'GIF')
                const w = Number(g.images.downsized?.width ?? g.images.original.width) || 240
                const h = Number(g.images.downsized?.height ?? g.images.original.height) || 180
                const k = Math.min(1, 240 / Math.max(w, h))
                onPlace(st.fileId, w * k, h * k, { w, h })
              } catch {
                toast('Couldn’t download that GIF.', 'error')
              } finally {
                setAdding(null)
              }
            }}
          >
            <img src={g.images.fixed_width.url} alt={g.title} loading="lazy" className="block w-full" style={{ aspectRatio: `${g.images.fixed_width.width} / ${g.images.fixed_width.height}` }} />
          </button>
        ))}
      </div>
      <div className="mt-2 flex items-center justify-between text-[11px] text-[var(--text-3)]">
        <span>Powered by GIPHY · GIFs you add are saved to My stickers so they work offline.</span>
        <button className="underline" onClick={() => void updateSettings({ giphyKey: undefined })}>
          Change key
        </button>
      </div>
    </div>
  )
}
