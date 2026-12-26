import { useMemo, useRef, useState } from 'react'
import { useNavigate } from 'react-router-dom'
import { useLiveQuery } from 'dexie-react-hooks'
import { ArrowDown, ArrowUp, Clapperboard, Ellipsis, Heart, ListVideo, Pencil, Play, Plus, Timer, Trash2, X } from 'lucide-react'
import { db } from '../db/db'
import type { Playlist, StudyVideo } from '../db/types'
import { Page, PageHeader } from '../components/Page'
import { Badge, EmptyState, Field, GlassButton, GlassDialog, GlassPanel, GlassPopover, confirmDialog, toast } from '../components/glass'
import { fetchOEmbed, parseYouTubeId, thumbUrl, watchUrl } from '../lib/youtube'
import { useFocus } from '../stores/focus'
import { cx, newId, nowIso } from '../lib/util'

type Sort = 'recent' | 'title'

export function StudyPage() {
  const videos = useLiveQuery(() => db.videos.toArray(), []) ?? []
  const categories = useLiveQuery(() => db.videoCategories.toArray(), []) ?? []
  const playlists = useLiveQuery(() => db.playlists.toArray(), []) ?? []
  const [q, setQ] = useState('')
  const [cat, setCat] = useState<string>('')
  const [fav, setFav] = useState(false)
  const [plId, setPlId] = useState<string>('')
  const [sort, setSort] = useState<Sort>('recent')
  const [addOpen, setAddOpen] = useState(false)
  const [edit, setEdit] = useState<StudyVideo | null>(null)
  const [catOpen, setCatOpen] = useState(false)
  const [plEdit, setPlEdit] = useState<Playlist | 'new' | null>(null)
  const catMap = useMemo(() => new Map(categories.map((c) => [c.id, c])), [categories])
  const playlist = playlists.find((p) => p.id === plId)

  const shown = useMemo(() => {
    const s = q.trim().toLowerCase()
    let list = videos.filter((v) => (!cat || v.categoryId === cat) && (!fav || v.favorite) && (!s || (v.title + ' ' + v.channel + ' ' + v.description).toLowerCase().includes(s)))
    if (playlist) {
      const order = new Map(playlist.videoIds.map((id, i) => [id, i]))
      list = list.filter((v) => order.has(v.id)).sort((a, b) => order.get(a.id)! - order.get(b.id)!)
    } else list.sort((a, b) => (sort === 'title' ? a.title.localeCompare(b.title) : b.createdAt.localeCompare(a.createdAt)))
    return list
  }, [videos, q, cat, fav, playlist, sort])

  const chip = (active: boolean, onClick: () => void, label: React.ReactNode, key: string) => (
    <button
      key={key}
      onClick={onClick}
      aria-pressed={active}
      className={cx('glass-control flex h-9 shrink-0 items-center gap-1.5 rounded-full border px-3.5 text-[13px] font-medium', active ? 'border-transparent bg-[var(--accent)] text-[var(--on-accent)] hover:bg-[var(--accent)]' : 'hairline bg-[var(--glass-fill)]')}
    >
      {label}
    </button>
  )

  return (
    <Page wide>
      <PageHeader
        title="Study With Me"
        subtitle="Your curated library of study videos. Plays with the official YouTube player."
        actions={
          <GlassButton variant="primary" icon={<Plus size={18} />} onClick={() => setAddOpen(true)} data-testid="add-video">
            Add video
          </GlassButton>
        }
      />
      <div className="no-scrollbar mb-3 flex items-center gap-2 overflow-x-auto pb-1">
        {chip(!cat, () => setCat(''), 'All', 'all')}
        {categories.map((c) => chip(cat === c.id, () => setCat(cat === c.id ? '' : c.id), c.name, c.id))}
        <button onClick={() => setCatOpen(true)} className="glass-control flex h-9 shrink-0 items-center gap-1 rounded-full px-3 text-[13px] text-[var(--accent-text)]">
          <Pencil size={13} /> Categories
        </button>
      </div>
      <div className="mb-5 flex flex-wrap items-center gap-2">
        <input className="field h-10 min-w-52 flex-1" placeholder="Search title or creator" value={q} onChange={(e) => setQ(e.target.value)} aria-label="Search videos" />
        {chip(fav, () => setFav((f) => !f), <><Heart size={14} fill={fav ? 'currentColor' : 'none'} /> Favourites</>, 'fav')}
        <select className="field h-10" value={plId} onChange={(e) => setPlId(e.target.value)} aria-label="Playlist filter">
          <option value="">All videos</option>
          {playlists.map((p) => (
            <option key={p.id} value={p.id}>
              ▶ {p.name} ({p.videoIds.length})
            </option>
          ))}
        </select>
        {!playlist && (
          <select className="field h-10" value={sort} onChange={(e) => setSort(e.target.value as Sort)} aria-label="Sort">
            <option value="recent">Recently added</option>
            <option value="title">Title</option>
          </select>
        )}
        <GlassButton variant="glass" icon={<ListVideo size={17} />} onClick={() => setPlEdit('new')}>
          New playlist
        </GlassButton>
      </div>

      {playlist && (
        <GlassPanel className="mb-5 flex flex-wrap items-center gap-3 p-4">
          <ListVideo size={22} className="text-[var(--accent-text)]" />
          <div className="min-w-0 flex-1">
            <div className="text-[17px] font-semibold">
              {playlist.favorite && '★ '}
              {playlist.name}
            </div>
            <div className="text-[13px] text-[var(--text-2)]">{playlist.videoIds.length} videos · plays in order</div>
          </div>
          <GlassButton
            variant="primary"
            icon={<Play size={16} />}
            disabled={!playlist.videoIds.length}
            onClick={() => useFocus.getState().openVideo(playlist.videoIds[0], playlist.videoIds)}
          >
            Play all
          </GlassButton>
          <GlassButton variant="glass" icon={<Plus size={16} />} onClick={() => setPlEdit(playlist)} data-testid="playlist-add-videos">
            Add / remove videos
          </GlassButton>
        </GlassPanel>
      )}

      {!videos.length ? (
        <GlassPanel>
          <EmptyState
            icon={<Clapperboard size={26} />}
            title="Your library is empty"
            body="Paste any YouTube link — watch pages, youtu.be links and Shorts all work."
            action={
              <div className="flex flex-wrap justify-center gap-2">
                <GlassButton variant="primary" icon={<Plus size={18} />} onClick={() => setAddOpen(true)}>
                  Add a video
                </GlassButton>
                <GlassButton variant="glass" onClick={() => void addSample()}>
                  Add a sample video
                </GlassButton>
              </div>
            }
          />
        </GlassPanel>
      ) : !shown.length ? (
        <GlassPanel>
          <EmptyState icon={<Clapperboard size={26} />} title="No videos match" body={playlist ? 'This playlist is empty — add videos from their ••• menu.' : 'Try a different filter.'} />
        </GlassPanel>
      ) : (
        <div className="grid grid-cols-[repeat(auto-fill,minmax(250px,1fr))] gap-5">
          {shown.map((v) => (
            <VideoCard key={v.id} video={v} category={v.categoryId ? catMap.get(v.categoryId)?.name : undefined} playlists={playlists} inPlaylist={playlist} onEdit={() => setEdit(v)} queue={shown.map((x) => x.id)} />
          ))}
        </div>
      )}

      <AddVideoDialog open={addOpen} onClose={() => setAddOpen(false)} defaultCategory={cat} />
      {edit && <EditVideoDialog video={edit} onClose={() => setEdit(null)} />}
      <CategoriesDialog open={catOpen} onClose={() => setCatOpen(false)} />
      {plEdit && <PlaylistDialog playlist={plEdit === 'new' ? null : plEdit} videos={videos} onClose={() => setPlEdit(null)} onDeleted={() => setPlId('')} onSaved={(id) => setPlId(id)} />}
    </Page>
  )
}

async function addSample() {
  // A clearly-labelled sample. Metadata is entered by hand (no YouTube API is connected).
  const now = nowIso()
  const id = 'jfKfPfyJRdk'
  if (await db.videos.where('videoId').equals(id).count()) return
  await db.videos.add({
    id: newId(),
    videoId: id,
    url: watchUrl(id),
    title: 'lofi hip hop radio – beats to relax/study to',
    channel: 'Lofi Girl',
    description: 'Sample entry added by Samut. Live streams may be offline at times.',
    categoryId: 'cat-lo-fi',
    favorite: false,
    sample: true,
    createdAt: now,
    updatedAt: now,
  })
  toast('Sample video added (marked “Sample”)', 'success')
}

function VideoCard({
  video,
  category,
  playlists,
  inPlaylist,
  onEdit,
  queue,
}: {
  video: StudyVideo
  category?: string
  playlists: Playlist[]
  inPlaylist?: Playlist
  onEdit: () => void
  queue: string[]
}) {
  const nav = useNavigate()
  const ref = useRef<HTMLButtonElement>(null)
  const [menu, setMenu] = useState(false)
  const [imgErr, setImgErr] = useState(false)
  const play = () => useFocus.getState().openVideo(video.id, inPlaylist ? inPlaylist.videoIds : queue)
  const idx = inPlaylist?.videoIds.indexOf(video.id) ?? -1
  const move = (d: -1 | 1) => {
    if (!inPlaylist) return
    const ids = [...inPlaylist.videoIds]
    const j = idx + d
    if (j < 0 || j >= ids.length) return
    ;[ids[idx], ids[j]] = [ids[j], ids[idx]]
    void db.playlists.update(inPlaylist.id, { videoIds: ids, updatedAt: nowIso() })
  }
  return (
    <div className="group" data-testid="video-card">
      <button onClick={play} className="relative block aspect-video w-full overflow-hidden rounded-[18px] bg-black/80 shadow-[0_10px_30px_rgba(0,0,0,0.18)] transition-transform group-hover:-translate-y-0.5" aria-label={`Play ${video.title}`}>
        {!imgErr ? (
          <img src={thumbUrl(video.videoId)} alt="" loading="lazy" className="h-full w-full object-cover transition-transform duration-500 group-hover:scale-[1.03]" onError={() => setImgErr(true)} />
        ) : (
          <div className="flex h-full items-center justify-center text-white/60">
            <Clapperboard size={30} />
          </div>
        )}
        <span className="absolute inset-0 flex items-center justify-center opacity-0 transition-opacity group-hover:opacity-100">
          <span className="glass flex h-14 w-14 items-center justify-center rounded-full">
            <Play size={24} className="ml-0.5" />
          </span>
        </span>
        {video.sample && <span className="absolute top-2 left-2 rounded-full bg-black/70 px-2 py-0.5 text-[11px] font-semibold text-white">Sample</span>}
        {video.durationSec ? <span className="absolute right-2 bottom-2 rounded bg-black/75 px-1.5 text-[11px] text-white">{Math.round(video.durationSec / 60)} min</span> : null}
      </button>
      <div className="mt-2 flex items-start gap-2 px-1">
        <div className="min-w-0 flex-1">
          <div className="line-clamp-2 text-[14px] leading-snug font-semibold">{video.title || 'Untitled video'}</div>
          <div className="mt-0.5 flex flex-wrap items-center gap-1.5 text-[12px] text-[var(--text-2)]">
            {video.channel && <span>{video.channel}</span>}
            {category && <Badge>{category}</Badge>}
          </div>
        </div>
        <GlassButton
          iconOnly
          size="sm"
          aria-label={video.favorite ? 'Unfavourite' : 'Favourite'}
          icon={<Heart size={17} fill={video.favorite ? '#ff2d55' : 'none'} color={video.favorite ? '#ff2d55' : 'currentColor'} />}
          onClick={() => void db.videos.update(video.id, { favorite: !video.favorite, updatedAt: nowIso() })}
        />
        <GlassButton ref={ref} iconOnly size="sm" aria-label="Video options" icon={<Ellipsis size={18} />} onClick={() => setMenu((m) => !m)} />
      </div>
      <GlassPopover anchor={ref.current} open={menu} onClose={() => setMenu(false)} className="w-60">
        <MenuBtn onClick={() => (setMenu(false), play())} icon={<Play size={16} />} label="Play here" />
        <MenuBtn
          onClick={() => {
            setMenu(false)
            const f = useFocus.getState()
            f.openVideo(video.id, queue)
            if (f.timer.status === 'idle') f.start()
            nav('/focus')
          }}
          icon={<Timer size={16} />}
          label="Start focus with this video"
        />
        <MenuBtn onClick={() => (setMenu(false), onEdit())} icon={<Pencil size={16} />} label="Edit details" />
        <a href={watchUrl(video.videoId)} target="_blank" rel="noopener noreferrer" className="glass-control flex h-10 w-full items-center gap-3 rounded-[10px] px-3 text-[14px]">
          ↗ Open on YouTube
        </a>
        {inPlaylist && (
          <>
            <div className="my-1 h-px bg-[var(--separator)]" />
            <MenuBtn onClick={() => move(-1)} icon={<ArrowUp size={16} />} label="Move up in playlist" />
            <MenuBtn onClick={() => move(1)} icon={<ArrowDown size={16} />} label="Move down in playlist" />
          </>
        )}
        <div className="px-3 pt-2 pb-1 text-[11px] font-semibold text-[var(--text-3)] uppercase">Add to playlist</div>
        {playlists.map((p) => {
          const on = p.videoIds.includes(video.id)
          return (
            <MenuBtn
              key={p.id}
              onClick={() => {
                setMenu(false)
                void db.playlists.update(p.id, { videoIds: on ? p.videoIds.filter((x) => x !== video.id) : [...p.videoIds, video.id], updatedAt: nowIso() })
                toast(on ? `Removed from “${p.name}”` : `Added to “${p.name}”`, 'success')
              }}
              icon={<span aria-hidden className={cx('flex h-5 w-5 items-center justify-center rounded-full border text-[12px]', on ? 'border-[var(--accent)] bg-[var(--accent)] text-[var(--on-accent)]' : 'border-[var(--separator)]')}>{on ? '✓' : '+'}</span>}
              label={on ? `In “${p.name}” — remove` : p.name}
            />
          )
        })}
        {!playlists.length && <div className="px-3 pb-2 text-[12px] text-[var(--text-2)]">No playlists yet — tap “New playlist” at the top.</div>}
        <div className="my-1 h-px bg-[var(--separator)]" />
        <MenuBtn
          danger
          onClick={async () => {
            setMenu(false)
            if (await confirmDialog({ title: 'Remove this video from your library?', confirmLabel: 'Remove', danger: true })) {
              await db.transaction('rw', db.videos, db.playlists, async () => {
                await db.videos.delete(video.id)
                await db.playlists.toCollection().modify((p) => {
                  p.videoIds = p.videoIds.filter((x) => x !== video.id)
                })
              })
              if (useFocus.getState().videoId === video.id) useFocus.getState().openVideo(null)
            }
          }}
          icon={<Trash2 size={16} />}
          label="Remove from library"
        />
      </GlassPopover>
    </div>
  )
}

function MenuBtn({ onClick, icon, label, danger }: { onClick: () => void; icon: React.ReactNode; label: string; danger?: boolean }) {
  return (
    <button onClick={onClick} className={cx('glass-control flex h-10 w-full items-center gap-3 rounded-[10px] px-3 text-left text-[14px]', danger && 'text-[var(--danger)]')}>
      {icon}
      <span className="truncate">{label}</span>
    </button>
  )
}

function AddVideoDialog({ open, onClose, defaultCategory }: { open: boolean; onClose: () => void; defaultCategory: string }) {
  const categories = useLiveQuery(() => db.videoCategories.toArray(), []) ?? []
  const [url, setUrl] = useState('')
  const [title, setTitle] = useState('')
  const [channel, setChannel] = useState('')
  const [description, setDescription] = useState('')
  const [categoryId, setCategoryId] = useState(defaultCategory)
  const [favorite, setFavorite] = useState(false)
  const [looking, setLooking] = useState(false)
  const [fetched, setFetched] = useState<null | boolean>(null)
  const id = parseYouTubeId(url)
  const invalid = url.trim().length > 0 && !id

  const reset = () => {
    setUrl('')
    setTitle('')
    setChannel('')
    setDescription('')
    setFavorite(false)
    setFetched(null)
  }
  const lookup = async (vid: string) => {
    setLooking(true)
    const meta = await fetchOEmbed(vid)
    setLooking(false)
    setFetched(!!meta)
    if (meta) {
      setTitle((t) => t || meta.title)
      setChannel((c) => c || meta.channel)
    }
  }
  const save = async () => {
    if (!id) return
    if (await db.videos.where('videoId').equals(id).count()) {
      toast('That video is already in your library.', 'info')
      return
    }
    const now = nowIso()
    await db.videos.add({
      id: newId(),
      videoId: id,
      url: watchUrl(id),
      title: title.trim() || 'Untitled video',
      channel: channel.trim(),
      description: description.trim(),
      categoryId: categoryId || undefined,
      favorite,
      sample: false,
      createdAt: now,
      updatedAt: now,
    })
    toast('Video added', 'success')
    reset()
    onClose()
  }
  return (
    <GlassDialog
      open={open}
      onClose={() => (reset(), onClose())}
      title="Add a YouTube video"
      width={520}
      footer={
        <>
          <GlassButton onClick={() => (reset(), onClose())}>Cancel</GlassButton>
          <GlassButton variant="primary" disabled={!id} onClick={save} data-testid="save-video">
            Add to library
          </GlassButton>
        </>
      }
    >
      <div className="flex flex-col gap-4">
        <Field label="YouTube link" hint={invalid ? undefined : 'watch links, youtu.be links and Shorts are supported'}>
          <input
            className={cx('field', invalid && 'border-[var(--danger)]')}
            value={url}
            placeholder="https://www.youtube.com/watch?v=…"
            onChange={(e) => {
              setUrl(e.target.value)
              setFetched(null)
              const v = parseYouTubeId(e.target.value)
              if (v) void lookup(v)
            }}
            data-autofocus
            aria-invalid={invalid}
            data-testid="video-url"
          />
        </Field>
        {invalid && (
          <p className="-mt-2 text-[13px] text-[var(--danger)]" role="alert">
            That doesn’t look like a YouTube video link.
          </p>
        )}
        {id && (
          <div className="flex gap-3">
            <img src={thumbUrl(id, 'mq')} alt="" className="aspect-video w-36 rounded-lg bg-black object-cover" />
            <div className="text-[12px] text-[var(--text-2)]">
              Video id <code>{id}</code>
              <br />
              {looking ? 'Looking up title…' : fetched === true ? 'Title and channel filled in from YouTube (you can edit them).' : fetched === false ? 'Couldn’t look up details — please enter a title.' : ''}
            </div>
          </div>
        )}
        <Field label="Title">
          <input className="field" value={title} onChange={(e) => setTitle(e.target.value)} />
        </Field>
        <div className="grid grid-cols-2 gap-3">
          <Field label="Creator / channel">
            <input className="field" value={channel} onChange={(e) => setChannel(e.target.value)} />
          </Field>
          <Field label="Category">
            <select className="field" value={categoryId} onChange={(e) => setCategoryId(e.target.value)}>
              <option value="">None</option>
              {categories.map((c) => (
                <option key={c.id} value={c.id}>
                  {c.name}
                </option>
              ))}
            </select>
          </Field>
        </div>
        <Field label="Description">
          <textarea className="field" value={description} onChange={(e) => setDescription(e.target.value)} />
        </Field>
        <label className="flex items-center gap-2 text-[14px]">
          <input type="checkbox" className="h-5 w-5 accent-[var(--accent)]" checked={favorite} onChange={(e) => setFavorite(e.target.checked)} /> Favourite
        </label>
      </div>
    </GlassDialog>
  )
}

function EditVideoDialog({ video, onClose }: { video: StudyVideo; onClose: () => void }) {
  const categories = useLiveQuery(() => db.videoCategories.toArray(), []) ?? []
  const [v, setV] = useState(video)
  return (
    <GlassDialog
      open
      onClose={onClose}
      title="Edit video"
      width={500}
      footer={
        <>
          <GlassButton onClick={onClose}>Cancel</GlassButton>
          <GlassButton
            variant="primary"
            onClick={async () => {
              await db.videos.put({ ...v, title: v.title.trim() || 'Untitled video', updatedAt: nowIso() })
              onClose()
            }}
          >
            Save
          </GlassButton>
        </>
      }
    >
      <div className="flex flex-col gap-4">
        <Field label="Title">
          <input className="field" value={v.title} onChange={(e) => setV({ ...v, title: e.target.value })} />
        </Field>
        <Field label="Creator / channel">
          <input className="field" value={v.channel} onChange={(e) => setV({ ...v, channel: e.target.value })} />
        </Field>
        <Field label="Category">
          <select className="field" value={v.categoryId ?? ''} onChange={(e) => setV({ ...v, categoryId: e.target.value || undefined })}>
            <option value="">None</option>
            {categories.map((c) => (
              <option key={c.id} value={c.id}>
                {c.name}
              </option>
            ))}
          </select>
        </Field>
        <Field label="Description">
          <textarea className="field" value={v.description} onChange={(e) => setV({ ...v, description: e.target.value })} />
        </Field>
        <Field label="Duration (minutes, optional)">
          <input type="number" min={0} className="field" value={v.durationSec ? Math.round(v.durationSec / 60) : ''} onChange={(e) => setV({ ...v, durationSec: e.target.value ? Number(e.target.value) * 60 : undefined })} />
        </Field>
        <label className="flex items-center gap-2 text-[14px]">
          <input type="checkbox" className="h-5 w-5 accent-[var(--accent)]" checked={v.favorite} onChange={(e) => setV({ ...v, favorite: e.target.checked })} /> Favourite
        </label>
      </div>
    </GlassDialog>
  )
}

function CategoriesDialog({ open, onClose }: { open: boolean; onClose: () => void }) {
  const categories = useLiveQuery(() => db.videoCategories.toArray(), []) ?? []
  const [name, setName] = useState('')
  return (
    <GlassDialog open={open} onClose={onClose} title="Categories" width={420}>
      <div className="flex flex-col gap-1">
        {categories.map((c) => (
          <div key={c.id} className="flex h-10 items-center gap-2 px-1">
            <span className="flex-1 text-[14px]">{c.name}</span>
            {c.builtin ? (
              <span className="text-[11px] text-[var(--text-3)]">Default</span>
            ) : (
              <GlassButton
                iconOnly
                size="sm"
                aria-label={`Delete ${c.name}`}
                icon={<X size={15} />}
                onClick={async () => {
                  if (await confirmDialog({ title: `Delete category “${c.name}”?`, body: 'Videos in it are kept and become uncategorised.', confirmLabel: 'Delete', danger: true })) {
                    await db.transaction('rw', db.videoCategories, db.videos, async () => {
                      await db.videoCategories.delete(c.id)
                      await db.videos.where('categoryId').equals(c.id).modify((v) => void delete v.categoryId)
                    })
                  }
                }}
              />
            )}
          </div>
        ))}
        <form
          className="mt-2 flex gap-2"
          onSubmit={async (e) => {
            e.preventDefault()
            const n = name.trim()
            if (!n) return
            setName('')
            await db.videoCategories.add({ id: newId(), name: n, builtin: false, createdAt: nowIso() })
          }}
        >
          <input className="field flex-1" placeholder="New category" value={name} onChange={(e) => setName(e.target.value)} />
          <GlassButton type="submit" variant="primary">
            Add
          </GlassButton>
        </form>
      </div>
    </GlassDialog>
  )
}

function PlaylistDialog({
  playlist,
  videos,
  onClose,
  onDeleted,
  onSaved,
}: {
  playlist: Playlist | null
  videos: StudyVideo[]
  onClose: () => void
  onDeleted: () => void
  onSaved: (id: string) => void
}) {
  const [name, setName] = useState(playlist?.name ?? '')
  const [favorite, setFavorite] = useState(playlist?.favorite ?? false)
  // keeps the playlist's order; newly ticked videos go to the end
  const [picked, setPicked] = useState<string[]>(playlist?.videoIds ?? [])
  const [err, setErr] = useState('')
  const toggle = (id: string) => setPicked((p) => (p.includes(id) ? p.filter((x) => x !== id) : [...p, id]))
  const save = async () => {
    if (!name.trim()) return setErr('Give the playlist a name.')
    const now = nowIso()
    const videoIds = picked.filter((id) => videos.some((v) => v.id === id))
    if (playlist) {
      await db.playlists.update(playlist.id, { name: name.trim(), favorite, videoIds, updatedAt: now })
      onSaved(playlist.id)
    } else {
      const id = newId()
      await db.playlists.add({ id, name: name.trim(), videoIds, favorite, createdAt: now, updatedAt: now })
      onSaved(id)
    }
    toast(`“${name.trim()}” saved with ${videoIds.length} video${videoIds.length === 1 ? '' : 's'}`, 'success')
    onClose()
  }
  return (
    <GlassDialog
      open
      onClose={onClose}
      title={playlist ? 'Edit playlist' : 'New playlist'}
      width={480}
      footer={
        <>
          {playlist && (
            <GlassButton
              variant="ghost"
              className="mr-auto text-[var(--danger)]"
              onClick={async () => {
                if (await confirmDialog({ title: `Delete playlist “${playlist.name}”?`, body: 'The videos stay in your library.', confirmLabel: 'Delete', danger: true })) {
                  await db.playlists.delete(playlist.id)
                  onDeleted()
                  onClose()
                }
              }}
            >
              Delete
            </GlassButton>
          )}
          <GlassButton onClick={onClose}>Cancel</GlassButton>
          <GlassButton variant="primary" onClick={() => void save()} data-testid="playlist-save">
            Save
          </GlassButton>
        </>
      }
    >
      <div className="flex flex-col gap-4">
        <Field label="Name">
          <input className="field" value={name} onChange={(e) => (setName(e.target.value), setErr(''))} placeholder="e.g. Lo-fi mornings" aria-label="Playlist name" data-autofocus />
          {err && <p className="mt-1 text-[12px] text-[var(--danger)]">{err}</p>}
        </Field>
        <label className="flex items-center gap-2 text-[14px]">
          <input type="checkbox" className="h-5 w-5 accent-[var(--accent)]" checked={favorite} onChange={(e) => setFavorite(e.target.checked)} /> Favourite playlist
        </label>
        <div>
          <div className="mb-2 flex items-center justify-between text-[13px] font-semibold text-[var(--text-2)]">
            <span>Videos in this playlist</span>
            <span className="tabular-nums">{picked.length} selected</span>
          </div>
          {!videos.length ? (
            <p className="text-[13px] text-[var(--text-2)]">Your library is empty — add videos first, then pick them here.</p>
          ) : (
            <div className="flex flex-col gap-1">
              {videos.map((v) => {
                const on = picked.includes(v.id)
                const n = picked.indexOf(v.id) + 1
                return (
                  <button
                    key={v.id}
                    onClick={() => toggle(v.id)}
                    aria-pressed={on}
                    data-testid="playlist-video"
                    className={cx('glass-control flex min-h-14 items-center gap-3 rounded-[12px] px-2 py-1.5 text-left', on && 'bg-[var(--accent-soft)]')}
                  >
                    <span className={cx('flex h-6 w-6 shrink-0 items-center justify-center rounded-full border text-[12px] font-semibold', on ? 'border-[var(--accent)] bg-[var(--accent)] text-[var(--on-accent)]' : 'border-[var(--separator)]')}>{on ? n : ''}</span>
                    <img src={thumbUrl(v.videoId, 'mq')} alt="" className="h-10 w-16 shrink-0 rounded-[6px] bg-black/60 object-cover" />
                    <span className="min-w-0 flex-1">
                      <span className="line-clamp-2 text-[14px] leading-snug font-medium">{v.title || 'Untitled video'}</span>
                      {v.channel && <span className="block truncate text-[12px] text-[var(--text-2)]">{v.channel}</span>}
                    </span>
                  </button>
                )
              })}
            </div>
          )}
          <p className="mt-2 text-[12px] text-[var(--text-3)]">Plays in the order you tick them. Reorder later from each video’s ••• menu.</p>
        </div>
      </div>
    </GlassDialog>
  )
}
