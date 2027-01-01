/* Study With Me as on the iPad (Shell/ShellStudy.swift): Library (All videos, Favourites, Recently added), Groups,
 * Playlists, search, sort, Select for several at once, and videos under headings. A video plays in the floating
 * player (StudyDock), which goes on over other pages. */
import { useMemo, useState, type ReactNode } from 'react'
import { useLiveQuery } from 'dexie-react-hooks'
import { ArrowDown, ArrowDownToLine, ArrowUp, ArrowUpDown, ArrowUpToLine, Check, CheckCircle2, Ellipsis, FolderClosed, Heart, History, ListMusic, ListPlus, ListVideo, MinusCircle, Pencil, Play, Plus, SkipForward, Trash2 } from 'lucide-react'
import { db } from '../db/db'
import type { Playlist, StudyVideo } from '../db/types'
import { addSampleVideo, addStudyVideo, deleteCategory, newCategory, newPlaylist, playlistMove, playlistSort, sortVideos, VIDEO_SORTS, videosBulk, type VideoSort } from '../features/study/library'
import { PaperButton, PaperChip, PaperChips, PaperEmpty, PaperHeader, PaperPage, askText, openMenu, useBackClose, useHold, type MenuItem } from '../app/paper'
import { confirmDialog, toast } from '../components/glass'
import { useFocus } from '../stores/focus'
import { thumbUrl } from '../lib/youtube'
import { nowIso } from '../lib/util'
import './study.css'

const plural = (n: number) => `${n} video${n === 1 ? '' : 's'}`
const play = (id: string, queue: string[]) => useFocus.getState().openVideo(id, queue)

export function StudyPage() {
  const videos = useLiveQuery(() => db.videos.toArray(), []) ?? []
  const categories = useLiveQuery(() => db.videoCategories.toArray(), []) ?? []
  const playlists = useLiveQuery(() => db.playlists.toArray(), []) ?? []
  const playingId = useFocus((s) => (s.videoOpen ? s.videoId : undefined))
  const queue = useFocus((s) => s.queue)
  const [list, setList] = useState('all') // all | fav | recent | cat:<id> | pl:<id>
  const [query, setQuery] = useState('')
  const [sort, setSortState] = useState<VideoSort>(() => (localStorage.getItem('orbit-video-sort') as VideoSort) || 'newest')
  const [plSort, setPlSort] = useState<VideoSort | null>(null)
  const [selecting, setSelecting] = useState(false)
  const [selected, setSelected] = useState<string[]>([])
  const [pickingFor, setPickingFor] = useState<string | null>(null)

  const q = query.trim().toLowerCase()
  const playlist = list.startsWith('pl:') ? playlists.find((p) => p.id === list.slice(3)) : undefined
  const catName = (id?: string) => categories.find((c) => c.id === id)?.name ?? ''
  const { shown, title } = useMemo(() => {
    let shown = videos
    let title = 'All videos'
    if (q) return { shown: sortVideos(videos.filter((v) => `${v.title}\n${v.channel}\n${catName(v.categoryId)}`.toLowerCase().includes(q)), sort), title: 'Results' }
    if (list === 'fav') [shown, title] = [videos.filter((v) => v.favorite), 'Favourites']
    if (list === 'recent') return { shown: sortVideos(videos, 'newest').slice(0, 20), title: 'Recently added' }
    if (list.startsWith('cat:')) [shown, title] = [videos.filter((v) => v.categoryId === list.slice(4)), catName(list.slice(4)) || 'Group']
    if (list.startsWith('pl:')) {
      shown = (playlist?.videoIds ?? []).map((id) => videos.find((v) => v.id === id)).filter((v): v is StudyVideo => !!v)
      return { shown: plSort ? sortVideos(shown, plSort) : shown, title: playlist?.name ?? 'Playlist' }
    }
    return { shown: sortVideos(shown, sort), title }
  }, [videos, categories, playlist, list, q, sort, plSort])

  const show = (key: string) => {
    setList(key)
    setQuery('')
    setPlSort(null)
  }
  const stopSelecting = () => {
    setSelecting(false)
    setSelected([])
    setPickingFor(null)
  }
  useBackClose(selecting, stopSelecting)

  const addVideo = () =>
    askText({
      title: 'Add a video',
      placeholder: 'YouTube link',
      button: 'Add',
      // (added while a group or playlist is open: straight into it)
      done: (url) => void addStudyVideo(url, { categoryId: list.startsWith('cat:') ? list.slice(4) : '', playlistId: list.startsWith('pl:') ? list.slice(3) : '' }).then((r) => toast(r.message, r.id ? 'success' : 'error')),
    })
  const askPlaylist = (ids: string[] = [], after?: () => void) =>
    askText({ title: 'New playlist', placeholder: 'Playlist name', button: 'Create', done: (name) => void newPlaylist(name, ids).then(after) })

  const sortItems = (): MenuItem[] =>
    playlist
      ? [{ label: 'Your order', checked: !plSort, onClick: () => setPlSort(null) }, ...VIDEO_SORTS.map(([k, label]) => ({ label, checked: plSort === k, onClick: () => setPlSort(k) }))]
      : VIDEO_SORTS.map(([k, label]) => ({
          label,
          checked: sort === k,
          onClick: () => {
            localStorage.setItem('orbit-video-sort', k)
            setSortState(k)
          },
        }))

  const playlistMenu = (p: Playlist): MenuItem[] => [
    { label: 'Play all', icon: <Play size={17} />, onClick: () => p.videoIds[0] && play(p.videoIds[0], p.videoIds) },
    {
      label: 'Add videos from your library…',
      icon: <ListPlus size={17} />,
      onClick: () => {
        show('all')
        setSelecting(true)
        setSelected([])
        setPickingFor(p.id)
      },
    },
    { label: 'Arrange by', icon: <ArrowUpDown size={17} />, items: VIDEO_SORTS.map(([k, label]) => ({ label, onClick: () => void playlistSort(p.id, k) })) },
    { label: 'Delete playlist', icon: <Trash2 size={17} />, danger: true, onClick: () => void db.playlists.delete(p.id).then(() => list === `pl:${p.id}` && show('all')) },
  ]

  const videoMenu = (v: StudyVideo): MenuItem[] => {
    const order = playlist?.videoIds ?? []
    const at = order.indexOf(v.id)
    const move = (to: number) => () => void playlistMove(playlist!.id, v.id, Math.max(0, Math.min(order.length - 1, to)))
    const group = (categoryId: string, label: string): MenuItem => ({ label, checked: (v.categoryId ?? '') === categoryId, onClick: () => void db.videos.update(v.id, { categoryId: categoryId || undefined, updatedAt: nowIso() }) })
    return [
      {
        label: 'Add to playlist',
        icon: <ListPlus size={17} />,
        items: [
          ...playlists.map((p) => ({
            label: p.name,
            checked: p.videoIds.includes(v.id),
            onClick: () => void db.playlists.update(p.id, { videoIds: p.videoIds.includes(v.id) ? p.videoIds.filter((x) => x !== v.id) : [...p.videoIds, v.id], updatedAt: nowIso() }),
          })),
          { label: 'New playlist…', icon: <Plus size={17} />, onClick: () => askPlaylist([v.id]) },
        ],
      },
      {
        label: 'Group',
        icon: <FolderClosed size={17} />,
        items: [
          group('', 'No group'),
          ...categories.map((c) => group(c.id, c.name)),
          { label: 'New group…', icon: <Plus size={17} />, onClick: () => askText({ title: 'New group', placeholder: 'Group name', button: 'Create', done: (name) => void newCategory(name).then((categoryId) => db.videos.update(v.id, { categoryId, updatedAt: nowIso() })) }) },
        ],
      },
      { label: 'Rename…', icon: <Pencil size={17} />, onClick: () => askText({ title: 'Rename video', value: v.title, button: 'Rename', done: (title) => void db.videos.update(v.id, { title, updatedAt: nowIso() }) }) },
      ...(playlist
        ? [
            {
              label: 'Arrange',
              icon: <ArrowUpDown size={17} />,
              items: [
                { label: 'Move to top', icon: <ArrowUpToLine size={17} />, disabled: at === 0, onClick: move(0) },
                { label: 'Move up', icon: <ArrowUp size={17} />, disabled: at === 0, onClick: move(at - 1) },
                { label: 'Move down', icon: <ArrowDown size={17} />, disabled: at >= order.length - 1, onClick: move(at + 1) },
                { label: 'Move to bottom', icon: <ArrowDownToLine size={17} />, disabled: at >= order.length - 1, onClick: move(order.length - 1) },
              ],
            },
            { label: 'Remove from this playlist', icon: <MinusCircle size={17} />, onClick: () => void videosBulk([v.id], 'playlistRemove', { playlistId: playlist.id }) },
          ]
        : []),
      {
        label: 'Delete video',
        icon: <Trash2 size={17} />,
        danger: true,
        onClick: () =>
          void videosBulk([v.id], 'delete').then(() => {
            if (useFocus.getState().videoId === v.id) useFocus.getState().openVideo(null)
          }),
      },
    ]
  }

  const groupMenu = (id: string): MenuItem[] => [
    { label: 'Delete group', icon: <Trash2 size={17} />, danger: true, onClick: () => void deleteCategory(id).then(() => list === `cat:${id}` && show('all')) },
  ]

  const bulk = async (action: string, o: Parameters<typeof videosBulk>[2] = {}) => {
    if (!selected.length) return
    const said = await videosBulk(selected, action, o)
    if (said) toast(said, 'success')
    setSelected([])
  }
  const every = shown.map((v) => v.id)
  const allPicked = selected.length > 0 && selected.length === every.length
  const target = playlists.find((p) => p.id === pickingFor)

  const sideItem = (key: string, name: string, count: number, icon: ReactNode) => (
    <SideItem key={key} on={list === key && !q} name={name} count={count} icon={icon} onClick={() => show(key)} />
  )

  // grouped by group when showing everything
  const groups: Array<[string, StudyVideo[]]> =
    list === 'all' && !q
      ? [...categories.map((c): [string, StudyVideo[]] => [c.name, shown.filter((v) => v.categoryId === c.id)]), ['Other', shown.filter((v) => !categories.some((c) => c.id === v.categoryId))] as [string, StudyVideo[]]]
      : [[title, shown]]
  const current = videos.find((v) => v.id === playingId)
  const pos = current ? Math.max(0, queue.indexOf(current.id)) + 1 : 0

  return (
    <PaperPage max={1300}>
      <PaperHeader
        title="Study With Me"
        eyebrow="Plays with the official YouTube player"
        actions={
          <>
            <PaperButton icon={<ArrowUpDown size={16} />} aria-label="Sort videos" onClick={(e) => openMenu(e.currentTarget, sortItems(), playlist ? 'Show this playlist' : 'Sort videos')}>
              {playlist ? (VIDEO_SORTS.find((s) => s[0] === plSort)?.[1] ?? 'Your order') : VIDEO_SORTS.find((s) => s[0] === sort)?.[1]}
            </PaperButton>
            <PaperButton icon={selecting ? <Check size={16} /> : <CheckCircle2 size={16} />} onClick={() => (selecting ? stopSelecting() : setSelecting(true))} data-testid="video-select">
              {selecting ? 'Done' : 'Select'}
            </PaperButton>
            <PaperButton icon={<ListPlus size={16} />} onClick={() => askPlaylist()} data-testid="new-playlist">
              New playlist
            </PaperButton>
            <PaperButton variant="primary" icon={<Plus size={16} />} onClick={addVideo} data-testid="add-video">
              Add video
            </PaperButton>
          </>
        }
      />
      <div className="st-cols">
        <aside className="st-side" aria-label="Library">
          <div className="pp-caps st-head">Library</div>
          {sideItem('all', 'All videos', videos.length, <ListVideo size={17} />)}
          {sideItem('fav', 'Favourites', videos.filter((v) => v.favorite).length, <Heart size={17} />)}
          {sideItem('recent', 'Recently added', Math.min(20, videos.length), <History size={17} />)}
          <div className="pp-caps st-head">Groups</div>
          {categories.map((c) => (
            <Held key={c.id} menu={() => groupMenu(c.id)} title={c.name}>
              {sideItem(`cat:${c.id}`, c.name, videos.filter((v) => v.categoryId === c.id).length, <span className="st-dot" />)}
            </Held>
          ))}
          <div className="pp-caps st-head">Playlists</div>
          {playlists.map((p) => (
            <Held key={p.id} menu={() => playlistMenu(p)} title={p.name}>
              {sideItem(`pl:${p.id}`, p.name, p.videoIds.length, <ListMusic size={17} />)}
            </Held>
          ))}
          {!playlists.length && <p className="pp-hint">None yet. New playlist, at the top, makes one.</p>}
        </aside>
        <div className="st-main">
          <div className="st-chips">
            <PaperChips label="Library">
              {[['all', 'All videos'], ['fav', 'Favourites'], ['recent', 'Recent']].map(([k, n]) => (
                <PaperChip key={k} on={!q && list === k} onClick={() => show(k)}>
                  {n}
                </PaperChip>
              ))}
              {playlists.map((p) => (
                <Held key={p.id} menu={() => playlistMenu(p)} title={p.name} inline>
                  <PaperChip on={!q && list === `pl:${p.id}`} onClick={() => show(`pl:${p.id}`)}>
                    <ListMusic size={14} /> {p.name}
                  </PaperChip>
                </Held>
              ))}
              {categories.map((c) => (
                <Held key={c.id} menu={() => groupMenu(c.id)} title={c.name} inline>
                  <PaperChip on={!q && list === `cat:${c.id}`} onClick={() => show(`cat:${c.id}`)}>
                    {c.name}
                  </PaperChip>
                </Held>
              ))}
            </PaperChips>
          </div>
          <input className="pp-field" type="search" placeholder="Search title, creator or group" aria-label="Search title, creator or group" value={query} onChange={(e) => setQuery(e.target.value)} />
          {selecting && (
            <div className="pp-card st-bar" data-testid="video-bulk">
              <b>{selected.length ? `${selected.length} selected` : 'Tap videos to select them'}</b>
              <div className="st-bar-row">
                <PaperButton onClick={() => setSelected(allPicked ? [] : every)}>{allPicked ? 'Select none' : 'Select all'}</PaperButton>
                {target ? (
                  <PaperButton
                    variant="primary"
                    disabled={!selected.length}
                    onClick={() =>
                      void bulk('playlistAdd', { playlistId: target.id }).then(() => {
                        stopSelecting()
                        show(`pl:${target.id}`)
                      })
                    }
                  >
                    Add to “{target.name}”
                  </PaperButton>
                ) : (
                  <>
                    <PaperButton
                      icon={<ListPlus size={15} />}
                      onClick={(e) =>
                        openMenu(e.currentTarget, [
                          ...playlists.map((p) => ({ label: p.name, onClick: () => void bulk('playlistAdd', { playlistId: p.id }) })),
                          { label: 'New playlist…', icon: <Plus size={17} />, onClick: () => selected.length && askPlaylist(selected, () => setSelected([])) },
                        ])
                      }
                    >
                      Add to playlist
                    </PaperButton>
                    <PaperButton
                      icon={<FolderClosed size={15} />}
                      onClick={(e) => openMenu(e.currentTarget, [{ label: 'No group', onClick: () => void bulk('category') }, ...categories.map((c) => ({ label: c.name, onClick: () => void bulk('category', { categoryId: c.id }) }))])}
                    >
                      Group
                    </PaperButton>
                    <PaperButton icon={<Heart size={15} />} onClick={() => void bulk('favorite', { on: true })}>
                      Favourite
                    </PaperButton>
                    {playlist && (
                      <PaperButton icon={<MinusCircle size={15} />} onClick={() => void bulk('playlistRemove', { playlistId: playlist.id })}>
                        Remove from playlist
                      </PaperButton>
                    )}
                    <PaperButton
                      variant="danger"
                      icon={<Trash2 size={15} />}
                      onClick={async () => {
                        const n = selected.length
                        if (n && (await confirmDialog({ title: `Delete ${n} video${n === 1 ? '' : 's'}?`, body: 'They’re removed from your library and every playlist.', confirmLabel: 'Delete', danger: true }))) await bulk('delete')
                      }}
                    >
                      Delete
                    </PaperButton>
                  </>
                )}
              </div>
            </div>
          )}
          {current && (
            <div className="pp-card st-now">
              <Play size={15} />
              <div className="st-now-words">
                <b>Playing: {current.title}</b>
                <small>{queue.length > 1 ? `${pos} of ${queue.length} in your queue · counts toward Focus` : 'Counts toward Focus'}</small>
              </div>
              <PaperButton icon={<SkipForward size={15} />} onClick={() => useFocus.getState().nextVideo()}>
                Next
              </PaperButton>
            </div>
          )}
          {!shown.length &&
            (q ? (
              <p className="pp-hint">No videos match. Try part of the title, the creator or a group.</p>
            ) : list === 'fav' ? (
              <PaperEmpty icon={<Heart size={28} />} title="No favourites yet" body="Tap the heart under a video to keep it here." />
            ) : (
              <PaperEmpty
                icon={<ListVideo size={28} />}
                title="No videos here yet"
                body="Add a study-with-me or lo-fi video with its YouTube link."
                action={
                  <>
                    <PaperButton variant="primary" icon={<Plus size={16} />} onClick={addVideo}>
                      Add video
                    </PaperButton>
                    {!videos.length && <PaperButton onClick={() => void addSampleVideo().then(() => toast('Sample video added (marked “Sample”)', 'success'))}>Add a sample video</PaperButton>}
                  </>
                }
              />
            ))}
          {groups
            .filter(([, vs]) => vs.length)
            .map(([name, vs]) => (
              <section key={name}>
                <div className="st-group">
                  <h2>{name}</h2>
                  <small>{plural(vs.length)}</small>
                  <PaperButton icon={<Play size={15} />} onClick={() => play(vs[0].id, vs.map((v) => v.id))}>
                    Play all
                  </PaperButton>
                </div>
                <div className="st-grid">
                  {vs.map((v) => (
                    <VideoCard
                      key={v.id}
                      video={v}
                      picked={selecting ? selected.includes(v.id) : null}
                      onPick={() => {
                        if (selecting) setSelected((s) => (s.includes(v.id) ? s.filter((x) => x !== v.id) : [...s, v.id]))
                        else play(v.id, vs.map((x) => x.id))
                      }}
                      menu={() => videoMenu(v)}
                    />
                  ))}
                </div>
              </section>
            ))}
        </div>
      </div>
    </PaperPage>
  )
}

function SideItem({ on, name, count, icon, onClick }: { on: boolean; name: string; count: number; icon: ReactNode; onClick: () => void }) {
  return (
    <button type="button" className={on ? 'st-item st-on' : 'st-item'} aria-pressed={on} onClick={onClick}>
      {icon}
      <span>{name}</span>
      <small>{count}</small>
    </button>
  )
}

/** hold (or right-click, or the S Pen's button) for the menu */
function Held({ menu, title, inline, children }: { menu: () => MenuItem[]; title: string; inline?: boolean; children: ReactNode }) {
  const hold = useHold((p) => openMenu(p.el, menu(), title))
  return (
    <div className={inline ? 'st-held st-inline' : 'st-held'} {...hold}>
      {children}
    </div>
  )
}

function VideoCard({ video, picked, onPick, menu }: { video: StudyVideo; picked: boolean | null; onPick: () => void; menu: () => MenuItem[] }) {
  const [broken, setBroken] = useState(false)
  const hold = useHold((p) => openMenu(p.el, menu(), video.title))
  const fav = video.favorite
  return (
    <div className="st-video" data-testid="video-card" {...hold}>
      <button type="button" className={picked ? 'st-thumb st-picked' : 'st-thumb'} onClick={onPick} aria-pressed={picked ?? undefined} aria-label={picked === null ? `Play ${video.title}` : `${picked ? 'Deselect' : 'Select'} ${video.title}`}>
        {broken ? <ListVideo size={28} /> : <img src={thumbUrl(video.videoId, 'mq')} alt="" loading="lazy" draggable={false} onError={() => setBroken(true)} />}
        {picked !== null && <span className="st-tick">{picked && <Check size={16} strokeWidth={3} />}</span>}
      </button>
      <div className="st-video-row">
        <div className="st-video-words">
          <b>{video.title || 'Untitled video'}</b>
          <small>
            {video.channel}
            {video.sample ? ' · Sample' : ''}
          </small>
        </div>
        <button type="button" className="st-icon" aria-label={fav ? 'Remove from favourites' : 'Add to favourites'} aria-pressed={fav} onClick={() => void db.videos.update(video.id, { favorite: !fav, updatedAt: nowIso() })}>
          <Heart size={18} fill={fav ? 'currentColor' : 'none'} />
        </button>
        <button type="button" className="st-icon" aria-label="Add to playlist or more" onClick={(e) => openMenu(e.currentTarget, menu(), video.title)}>
          <Ellipsis size={18} />
        </button>
      </div>
    </div>
  )
}
