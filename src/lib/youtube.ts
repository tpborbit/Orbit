/**
 * YouTube URL handling. Only the 11-character video id is trusted; everything
 * else in pasted input is discarded.
 */
const ID_RE = /^[A-Za-z0-9_-]{11}$/
const HOSTS = new Set(['youtube.com', 'www.youtube.com', 'm.youtube.com', 'music.youtube.com', 'youtube-nocookie.com', 'www.youtube-nocookie.com', 'youtu.be', 'www.youtu.be'])

export function parseYouTubeId(input: string): string | null {
  const raw = input.trim()
  if (!raw || raw.length > 2048) return null
  if (ID_RE.test(raw)) return raw
  let url: URL
  try {
    url = new URL(/^https?:\/\//i.test(raw) ? raw : `https://${raw}`)
  } catch {
    return null
  }
  if (url.protocol !== 'https:' && url.protocol !== 'http:') return null
  const host = url.hostname.toLowerCase()
  if (!HOSTS.has(host)) return null
  let id: string | null = null
  if (host.endsWith('youtu.be')) id = url.pathname.split('/')[1] ?? null
  else if (url.pathname === '/watch') id = url.searchParams.get('v')
  else {
    const m = /^\/(shorts|embed|live|v)\/([^/?#]+)/.exec(url.pathname)
    if (m) id = m[2]
  }
  return id && ID_RE.test(id) ? id : null
}

export const watchUrl = (id: string) => `https://www.youtube.com/watch?v=${id}`
export const thumbUrl = (id: string, q: 'mq' | 'hq' = 'hq') => `https://i.ytimg.com/vi/${id}/${q}default.jpg`

/** Try YouTube's public oEmbed endpoint for title/channel. Returns null when unavailable (offline, blocked, private). */
export async function fetchOEmbed(id: string): Promise<{ title: string; channel: string } | null> {
  const ctrl = new AbortController()
  const t = setTimeout(() => ctrl.abort(), 4000)
  try {
    const res = await fetch(`https://www.youtube.com/oembed?format=json&url=${encodeURIComponent(watchUrl(id))}`, { signal: ctrl.signal })
    if (!res.ok) return null
    const j = (await res.json()) as { title?: unknown; author_name?: unknown }
    return { title: typeof j.title === 'string' ? j.title.slice(0, 300) : '', channel: typeof j.author_name === 'string' ? j.author_name.slice(0, 120) : '' }
  } catch {
    return null
  } finally {
    clearTimeout(t)
  }
}

export const YT_ERRORS: Record<number, string> = {
  2: 'This video link is invalid.',
  5: 'This video cannot be played in this browser.',
  100: 'This video is unavailable — it may be private or removed.',
  101: 'The owner does not allow this video to be played inside other apps.',
  150: 'The owner does not allow this video to be played inside other apps (or it is restricted in your region or by age).',
  153: 'YouTube refused to play this video here.',
}
