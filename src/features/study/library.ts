/* Adding a video to the Study With Me library (the same for the iPad's Study page and the web's). */
import { db } from '../../db/db'
import type { StudyVideo } from '../../db/types'
import { newId, nowIso } from '../../lib/util'
import { fetchOEmbed, parseYouTubeId, watchUrl } from '../../lib/youtube'

/** adds the link; returns what to say, and the video's id in your library */
export async function addStudyVideo(url: string, o: { playlistId?: string; categoryId?: string } = {}): Promise<{ message: string; id?: string }> {
  const vid = parseYouTubeId(url)
  if (!vid) return { message: 'That isn’t a YouTube link.' }
  // added while a playlist is open: it goes into that playlist too
  const intoPlaylist = async (videoRowId: string) => {
    const pl = o.playlistId ? await db.playlists.get(o.playlistId) : undefined
    if (pl && !pl.videoIds.includes(videoRowId)) await db.playlists.update(pl.id, { videoIds: [...pl.videoIds, videoRowId], updatedAt: nowIso() })
    return pl
  }
  const existing = await db.videos.where('videoId').equals(vid).first()
  if (existing) {
    const pl = await intoPlaylist(existing.id)
    return { message: pl ? `Added to “${pl.name}” (it was already in your library)` : 'That video is already in your library.', id: existing.id }
  }
  const meta = await fetchOEmbed(vid).catch(() => null)
  const now = nowIso()
  const rowId = newId()
  await db.videos.add({ id: rowId, videoId: vid, url: watchUrl(vid), title: meta?.title || 'Untitled video', channel: meta?.channel ?? '', description: '', categoryId: o.categoryId || undefined, favorite: false, sample: false, createdAt: now, updatedAt: now })
  const pl = await intoPlaylist(rowId)
  return { message: pl ? `Video added to “${pl.name}”` : 'Video added', id: rowId }
}

export type VideoSort = 'newest' | 'oldest' | 'name' | 'nameDesc' | 'channel'
export const VIDEO_SORTS: Array<[VideoSort, string]> = [
  ['newest', 'Date added · newest first'],
  ['oldest', 'Date added · oldest first'],
  ['name', 'Name A–Z'],
  ['nameDesc', 'Name Z–A'],
  ['channel', 'Creator'],
]
export function sortVideos(list: StudyVideo[], by: string): StudyVideo[] {
  const cmp = (a: StudyVideo, b: StudyVideo) =>
    by === 'oldest' ? a.createdAt.localeCompare(b.createdAt)
    : by === 'name' ? a.title.localeCompare(b.title)
    : by === 'nameDesc' ? b.title.localeCompare(a.title)
    : by === 'channel' ? (a.channel || '').localeCompare(b.channel || '') || a.title.localeCompare(b.title)
    : b.createdAt.localeCompare(a.createdAt)
  return [...list].sort(cmp)
}

export async function newPlaylist(name: string, videoIds: string[] = []): Promise<string> {
  const now = nowIso()
  const id = newId()
  await db.playlists.add({ id, name: name.trim() || 'New playlist', videoIds, favorite: false, createdAt: now, updatedAt: now })
  return id
}

export type BulkAction = 'playlistAdd' | 'playlistRemove' | 'newPlaylist' | 'favorite' | 'category' | 'delete'
/** several videos at once (Select); returns what to say, when there is something to say */
export async function videosBulk(ids: string[], action: string, o: { playlistId?: string; name?: string; on?: boolean; categoryId?: string } = {}): Promise<string | null> {
  const now = nowIso()
  if (action === 'playlistAdd' || action === 'playlistRemove') {
    const pl = await db.playlists.get(o.playlistId ?? '')
    if (!pl) return null
    const videoIds = action === 'playlistAdd' ? [...pl.videoIds, ...ids.filter((x) => !pl.videoIds.includes(x))] : pl.videoIds.filter((x) => !ids.includes(x))
    await db.playlists.update(pl.id, { videoIds, updatedAt: now })
    return `${ids.length} video${ids.length === 1 ? '' : 's'} ${action === 'playlistAdd' ? 'added to' : 'removed from'} “${pl.name}”`
  }
  if (action === 'newPlaylist') await newPlaylist(o.name ?? '', ids)
  else if (action === 'favorite') await db.videos.bulkUpdate(ids.map((id) => ({ key: id, changes: { favorite: !!o.on, updatedAt: now } })))
  else if (action === 'category') await db.videos.bulkUpdate(ids.map((id) => ({ key: id, changes: { categoryId: o.categoryId || undefined, updatedAt: now } })))
  else if (action === 'delete') {
    await db.videos.bulkDelete(ids)
    for (const pl of await db.playlists.toArray()) if (pl.videoIds.some((x) => ids.includes(x))) await db.playlists.update(pl.id, { videoIds: pl.videoIds.filter((x) => !ids.includes(x)), updatedAt: now })
  }
  return null
}

/** one video of a playlist to a new place */
export async function playlistMove(id: string, videoId: string, to: number) {
  const pl = await db.playlists.get(id)
  if (!pl) return
  const ids = pl.videoIds.filter((x) => x !== videoId)
  ids.splice(Math.max(0, Math.min(ids.length, to || 0)), 0, videoId)
  await db.playlists.update(pl.id, { videoIds: ids, updatedAt: nowIso() })
}

/** the whole playlist by date, name or creator */
export async function playlistSort(id: string, by: string) {
  const pl = await db.playlists.get(id)
  if (!pl) return
  const vids = (await db.videos.bulkGet(pl.videoIds)).filter((v): v is StudyVideo => !!v)
  await db.playlists.update(pl.id, { videoIds: sortVideos(vids, by).map((v) => v.id), updatedAt: nowIso() })
}

/** a group of videos (Study With Me › a video's Group menu); the new one's id */
export async function newCategory(name: string): Promise<string> {
  const id = newId()
  await db.videoCategories.add({ id, name: name.trim() || 'New group', builtin: false, createdAt: nowIso() })
  return id
}

/** the videos stay, outside any group */
export async function deleteCategory(id: string) {
  await db.videos.where('categoryId').equals(id).modify({ categoryId: undefined, updatedAt: nowIso() })
  await db.videoCategories.delete(id)
}

/** the example offered by an empty library, marked "Sample" (its words are written here: no YouTube API) */
export async function addSampleVideo() {
  const videoId = 'jfKfPfyJRdk'
  if (await db.videos.where('videoId').equals(videoId).count()) return
  const now = nowIso()
  await db.videos.add({ id: newId(), videoId, url: watchUrl(videoId), title: 'lofi hip hop radio – beats to relax/study to', channel: 'Lofi Girl', description: 'Sample entry added by Samut. Live streams may be offline at times.', categoryId: 'cat-lo-fi', favorite: false, sample: true, createdAt: now, updatedAt: now })
}
