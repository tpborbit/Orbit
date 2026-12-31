/* Adding a video to the Study With Me library (the same for the iPad's Study page and the web's). */
import { db } from '../../db/db'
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
