/* AI shortcuts (ChatGPT, Gemini, Claude… or your own) in the side menu.
 * These sites don't allow being shown inside another app (they send X-Frame-Options), so a tap
 * opens them in the browser. On iPad, drag Safari into Slide Over to keep it floating over Orbit. */
import { useState } from 'react'
import { ArrowDown, ArrowUp, ExternalLink, Plus, RotateCcw, Trash2 } from 'lucide-react'
import type { AiLink } from '../../db/types'
import { updateSettingsWith } from '../../db/repo'
import { useSettings } from '../../stores/settings'
import { GlassButton, GlassPanel, toast } from '../../components/glass'
import { cx, newId } from '../../lib/util'

export const DEFAULT_AI_LINKS: AiLink[] = [
  { id: 'chatgpt', name: 'ChatGPT', url: 'https://chatgpt.com/' },
  { id: 'gemini', name: 'Gemini', url: 'https://gemini.google.com/app' },
  { id: 'claude', name: 'Claude', url: 'https://claude.ai/new' },
]

export function useAiLinks(): AiLink[] {
  return useSettings().aiLinks ?? DEFAULT_AI_LINKS
}

/** a soft colour per name, for the little initial badge (no brand logos) */
const BADGE = ['#10a37f', '#4f7cff', '#d97757', '#a35bd9', '#e0a400', '#2bb0c9']
function badgeColor(name: string) {
  let h = 0
  for (const ch of name) h = (h * 31 + ch.charCodeAt(0)) | 0
  return BADGE[Math.abs(h) % BADGE.length]
}
export function AiBadge({ link, size = 20 }: { link: AiLink; size?: number }) {
  return (
    <span className="flex shrink-0 items-center justify-center rounded-full font-bold text-white" style={{ width: size, height: size, fontSize: size * 0.5, background: badgeColor(link.name) }} aria-hidden>
      {link.name.trim().charAt(0).toUpperCase() || '?'}
    </span>
  )
}

const TIP_KEY = 'orbit-ai-tip'
export function openAi(link: AiLink) {
  window.open(link.url, '_blank', 'noopener,noreferrer')
  try {
    if (localStorage.getItem(TIP_KEY)) return
    localStorage.setItem(TIP_KEY, '1')
  } catch {
    return
  }
  if (/iPad|Macintosh/.test(navigator.userAgent) && navigator.maxTouchPoints > 1)
    toast('Tip: to keep it floating over Orbit, swipe up a little for the Dock and drag Safari onto Orbit (Slide Over). Move it to either side.', 'info', { duration: 9000 })
}

/** the AI section of the side menu */
export function AiSidebarSection({ expanded }: { expanded: boolean }) {
  const links = useAiLinks()
  if (!links.length) return null
  return (
    <div className="mt-3 border-t hairline pt-2" data-testid="sidebar-ai">
      {expanded && <div className="px-3 pb-1 text-[11px] font-semibold tracking-wide text-[var(--text-3)] uppercase">AI</div>}
      <div className={cx('flex flex-col gap-0.5', !expanded && 'items-center')}>
        {links.map((l) => (
          <button
            key={l.id}
            onClick={() => openAi(l)}
            title={expanded ? `Open ${l.name}` : l.name}
            aria-label={`Open ${l.name}`}
            className={cx('glass-control flex h-10 items-center gap-3 rounded-[12px] text-[14px] font-medium text-[var(--text-2)]', expanded ? 'px-3' : 'w-11 justify-center')}
            data-testid="ai-link"
          >
            <AiBadge link={l} />
            {expanded && (
              <>
                <span className="min-w-0 flex-1 truncate text-left">{l.name}</span>
                <ExternalLink size={13} className="text-[var(--text-3)]" />
              </>
            )}
          </button>
        ))}
      </div>
    </div>
  )
}

const validUrl = (u: string) => {
  try {
    const x = new URL(u.trim().startsWith('http') ? u.trim() : `https://${u.trim()}`)
    return x.protocol === 'https:' || x.protocol === 'http:' ? x.href : null
  } catch {
    return null
  }
}

/** Settings → AI shortcuts */
export function AiLinksSettings() {
  const links = useAiLinks()
  const [name, setName] = useState('')
  const [url, setUrl] = useState('')
  const save = (fn: (cur: AiLink[]) => AiLink[]) => void updateSettingsWith((s) => ({ aiLinks: fn(s.aiLinks ?? DEFAULT_AI_LINKS) }))
  const move = (id: string, d: -1 | 1) =>
    save((cur) => {
      const i = cur.findIndex((x) => x.id === id)
      const j = i + d
      if (i < 0 || j < 0 || j >= cur.length) return cur
      const next = [...cur]
      ;[next[i], next[j]] = [next[j], next[i]]
      return next
    })
  return (
    <GlassPanel className="p-1" data-testid="ai-settings">
      <div className="px-3 pt-2 pb-1 text-[12px] text-[var(--text-2)]">
        Shown in the side menu. They open in your browser — these AI sites don’t allow being shown inside other apps. On iPad, drag Safari into Slide Over to keep it floating
        over Orbit and move it to either side.
      </div>
      {links.map((l, i) => (
        <div key={l.id} className="flex h-11 items-center gap-3 rounded-[12px] px-3 hover:bg-[var(--hover)]" data-testid="ai-row">
          <AiBadge link={l} />
          <span className="min-w-0 flex-1 truncate text-[15px]">
            {l.name} <span className="text-[12px] text-[var(--text-3)]">{new URL(l.url).hostname}</span>
          </span>
          <GlassButton iconOnly size="sm" aria-label={`Move ${l.name} up`} icon={<ArrowUp size={15} />} disabled={i === 0} onClick={() => move(l.id, -1)} />
          <GlassButton iconOnly size="sm" aria-label={`Move ${l.name} down`} icon={<ArrowDown size={15} />} disabled={i === links.length - 1} onClick={() => move(l.id, 1)} />
          <GlassButton iconOnly size="sm" aria-label={`Remove ${l.name}`} icon={<Trash2 size={15} />} onClick={() => save((cur) => cur.filter((x) => x.id !== l.id))} />
        </div>
      ))}
      {!links.length && <p className="px-3 py-2 text-[13px] text-[var(--text-3)]">No AI shortcuts — the AI section is hidden from the side menu.</p>}
      <form
        className="flex flex-wrap items-center gap-2 px-2 pt-2 pb-1"
        onSubmit={(e) => {
          e.preventDefault()
          const href = validUrl(url)
          if (!name.trim() || !href) return toast('Enter a name and a web address (e.g. perplexity.ai).', 'error')
          save((cur) => [...cur, { id: newId(), name: name.trim().slice(0, 24), url: href }])
          setName('')
          setUrl('')
        }}
      >
        <input className="field h-9 min-h-9 w-[140px] py-1 text-[14px]" placeholder="Name" aria-label="AI name" value={name} onChange={(e) => setName(e.target.value)} />
        <input className="field h-9 min-h-9 min-w-0 flex-1 py-1 text-[14px]" placeholder="Web address" aria-label="AI web address" value={url} onChange={(e) => setUrl(e.target.value)} />
        <GlassButton type="submit" size="sm" variant="glass" icon={<Plus size={15} />}>
          Add
        </GlassButton>
      </form>
      <div className="px-2 pb-1">
        <GlassButton size="sm" variant="ghost" icon={<RotateCcw size={14} />} onClick={() => void updateSettingsWith(() => ({ aiLinks: undefined }))}>
          Reset to ChatGPT, Gemini, Claude
        </GlassButton>
      </div>
    </GlassPanel>
  )
}
