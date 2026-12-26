/* Settings → Appearance → Style: the Orbit looks and Paper (with its colours), each shown as a tiny preview of the app. */
import { Check } from 'lucide-react'
import type { PaperPalette, UiStyle } from '../../db/types'
import { PAPER_PALETTES, UI_STYLES } from '../../lib/accent'
import { cx } from '../../lib/util'

/** colours / shapes of each preview (not the live tokens, so every card shows its own look) */
const LOOK: Record<UiStyle, { bg: string; glow?: string; panel: string; border: string; text: string; sub: string; accent: string; radius: number; btnRadius: number; title?: string; font?: string }> = {
  original: { bg: '#eef0f5', glow: 'radial-gradient(60% 60% at 10% 0%, rgba(10,132,255,.35), transparent 70%), radial-gradient(50% 50% at 100% 30%, rgba(255,170,200,.35), transparent 70%)', panel: 'rgba(255,255,255,.7)', border: 'rgba(255,255,255,.9)', text: '#1d1d1f', sub: 'rgba(29,29,31,.35)', accent: '#0a84ff', radius: 10, btnRadius: 7 },
  cute: { bg: '#fdf1f6', glow: 'radial-gradient(60% 60% at 0% 0%, rgba(255,158,199,.45), transparent 70%), radial-gradient(60% 60% at 100% 100%, rgba(170,225,255,.45), transparent 70%)', panel: 'rgba(255,255,255,.8)', border: 'rgba(255,255,255,.95)', text: '#4a2a3a', sub: 'rgba(74,42,58,.3)', accent: '#ff9ec7', radius: 16, btnRadius: 99, font: "ui-rounded, 'SF Pro Rounded', 'Nunito Variable', Nunito, system-ui" },
  minimal: { bg: '#ffffff', panel: '#ffffff', border: 'rgba(0,0,0,.14)', text: '#111111', sub: 'rgba(17,17,17,.22)', accent: '#111111', radius: 5, btnRadius: 4 },
  paper: { bg: '#f4efe4', panel: '#fbf8f1', border: 'rgba(60,45,30,.16)', text: '#2a2520', sub: 'rgba(42,37,32,.25)', accent: '#b5532d', radius: 7, btnRadius: 5, title: "'Iowan Old Style', Palatino, Georgia, serif" },
  midnight: { bg: '#09090b', glow: 'radial-gradient(60% 60% at 20% 0%, rgba(139,92,246,.4), transparent 70%), radial-gradient(50% 50% at 100% 100%, rgba(6,182,212,.22), transparent 70%)', panel: 'rgba(24,24,27,.8)', border: 'rgba(255,255,255,.1)', text: '#fafafa', sub: 'rgba(250,250,250,.22)', accent: 'linear-gradient(135deg,#8b5cf6,#6366f1 55%,#06b6d4)', radius: 9, btnRadius: 99 },
}

function Preview({ id }: { id: UiStyle }) {
  const l = LOOK[id]
  return (
    <div className="relative h-[92px] w-full overflow-hidden" style={{ background: l.glow ? `${l.glow}, ${l.bg}` : l.bg, fontFamily: l.font }} aria-hidden>
      {/* sidebar */}
      <div className="absolute top-2 bottom-2 left-2 flex w-[30%] flex-col gap-1.5 p-1.5" style={{ background: l.panel, border: `1px solid ${l.border}`, borderRadius: l.radius }}>
        <div className="h-1.5 w-3/4 rounded-full" style={{ background: l.accent }} />
        <div className="h-1.5 w-2/3 rounded-full" style={{ background: l.sub }} />
        <div className="h-1.5 w-1/2 rounded-full" style={{ background: l.sub }} />
      </div>
      {/* page */}
      <div className="absolute top-2 right-2 left-[36%] text-[11px] leading-none font-bold" style={{ color: l.text, fontFamily: l.title ?? l.font }}>
        Today
      </div>
      <div className="absolute top-[26px] right-2 bottom-2 left-[36%] p-1.5" style={{ background: l.panel, border: `1px solid ${l.border}`, borderRadius: l.radius }}>
        <div className="mb-1 h-1.5 w-4/5 rounded-full" style={{ background: l.sub }} />
        <div className="mb-2 h-1.5 w-3/5 rounded-full" style={{ background: l.sub }} />
        <div className="h-[14px] w-[46px]" style={{ background: l.accent, borderRadius: l.btnRadius, boxShadow: id === 'midnight' ? '0 3px 12px rgba(139,92,246,.6)' : undefined }} />
      </div>
    </div>
  )
}

function Card({ id, on, onPick }: { id: UiStyle; on: boolean; onPick: () => void }) {
  const s = UI_STYLES.find((x) => x.id === id)!
  return (
    <button
      role="radio"
      aria-checked={on}
      aria-label={s.label}
      onClick={onPick}
      className={cx('overflow-hidden rounded-[14px] border text-left transition-transform active:scale-[0.98]', on ? 'border-[var(--accent)] ring-2 ring-[var(--accent-soft)]' : 'hairline')}
    >
      <Preview id={id} />
      <div className="flex items-start gap-1.5 bg-[var(--glass-solid)] px-2.5 py-2">
        <div className="min-w-0 flex-1">
          <div className="text-[13px] font-semibold">{s.label}</div>
          <div className="text-[11px] leading-snug text-[var(--text-2)]">{s.hint}</div>
        </div>
        {on && <Check size={16} className="mt-0.5 shrink-0 text-[var(--accent-text)]" />}
      </div>
    </button>
  )
}

/** Two theme groups: Orbit (Original, Cute, Minimal, Midnight) and Paper (with its planner colours) */
export function StylePicker({ value, onChange, paper, onPaper }: { value: UiStyle; onChange: (s: UiStyle) => void; paper?: PaperPalette; onPaper?: (p: PaperPalette | undefined) => void }) {
  const head = 'mb-1.5 text-[11px] font-semibold tracking-wide text-[var(--text-3)] uppercase'
  return (
    <div role="radiogroup" aria-label="App style" data-testid="style-picker" className="flex flex-col gap-4">
      <div data-testid="theme-orbit">
        <div className={head}>Samut</div>
        <div className="grid grid-cols-2 gap-2.5 sm:grid-cols-4">
          {(['original', 'cute', 'minimal', 'midnight'] as UiStyle[]).map((id) => (
            <Card key={id} id={id} on={value === id} onPick={() => onChange(id)} />
          ))}
        </div>
      </div>
      <div data-testid="theme-paper">
        <div className={head}>Paper</div>
        <div className="grid grid-cols-1 gap-2.5 sm:grid-cols-[minmax(0,1fr)_minmax(0,3fr)]">
          <Card id="paper" on={value === 'paper'} onPick={() => onChange('paper')} />
          <div className="grid grid-cols-5 gap-2" aria-label="Paper colours" data-testid="paper-palette">
            {([undefined, ...(Object.keys(PAPER_PALETTES) as PaperPalette[])] as Array<PaperPalette | undefined>).map((k) => {
              const p = k ? PAPER_PALETTES[k] : { label: 'Classic', dark: '#b5532d', mid: '#e8dcc8', light: '#f4efe4', sand: '#d9c7a7' }
              const on = value === 'paper' && paper === k
              return (
                <button
                  key={k ?? 'classic'}
                  aria-pressed={on}
                  aria-label={`Paper colours: ${p.label}`}
                  onClick={() => {
                    // one save for both (choosing a colour also switches to Paper)
                    if (onPaper) onPaper(k)
                    else onChange('paper')
                  }}
                  className={cx('flex flex-col gap-1.5 rounded-[12px] border p-1.5 text-left', on ? 'border-[var(--accent)] ring-2 ring-[var(--accent-soft)]' : 'hairline')}
                >
                  <span className="flex h-[54px] items-center justify-center rounded-[8px]" style={{ background: p.dark }}>
                    <span className="rounded-[4px] bg-[#f3efe8] px-2 py-0.5 text-[13px] italic" style={{ color: p.dark, fontFamily: "'Iowan Old Style', Palatino, Georgia, serif" }}>
                      Aa
                    </span>
                  </span>
                  <span className="flex gap-1">
                    {[p.mid, p.light, p.sand].map((c) => (
                      <span key={c} className="h-2 flex-1 rounded-[3px]" style={{ background: c }} />
                    ))}
                  </span>
                  <span className="truncate text-[12px] font-medium">{p.label}</span>
                </button>
              )
            })}
          </div>
        </div>
      </div>
    </div>
  )
}
