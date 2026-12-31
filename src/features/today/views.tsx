/* Today's drawings, as on the iPad (ShellPages.swift): the day as a bar from 06:00 to 22:00, the week as seven
 * bars, and the focus ring. */
import { format, startOfDay } from 'date-fns'
import { toast } from '../../components/glass/toast'
import { cx } from '../../lib/util'

export interface DayBlock {
  start: number
  end: number
  color: string
  /** planned time and events are dotted outlines, finished focus is solid */
  dashed: boolean
  title: string
}

const HOUR = 3_600_000

/** `still`: inside something tappable (a day of the week), so its blocks aren't buttons */
export function Timeline({ blocks, quiet, now, day = now, still }: { blocks: DayBlock[]; quiet: string; now: number; day?: number; still?: boolean }) {
  const Tag = still ? 'span' : 'button'
  const from = startOfDay(day).getTime() + 6 * HOUR
  const x = (t: number) => Math.max(0, Math.min(1, (t - from) / (16 * HOUR))) * 100
  const say = (b: DayBlock) => toast(`${format(b.start, 'HH:mm')}–${format(b.end, 'HH:mm')}  ${b.title || (b.dashed ? 'Planned' : 'Focus')}`, 'info')
  return (
    <div>
      <div className="relative h-[46px] rounded-[8px] bg-[var(--hover)]" data-testid="day-timeline" aria-label={blocks.length ? undefined : 'Nothing on this day'}>
        {blocks.map((b, i) => (
          <Tag
            key={i}
            {...(still ? {} : { type: 'button' as const, onClick: () => say(b) })}
            aria-label={`${format(b.start, 'HH:mm')} ${b.title}`}
            className={cx('absolute inset-y-[3px] min-w-1 overflow-hidden rounded-[6px] px-1.5 text-left text-[11px] font-semibold whitespace-nowrap', b.dashed ? 'border-[1.5px] border-dashed' : 'text-white')}
            style={{ left: `${x(b.start)}%`, width: `${Math.max(0.6, x(b.end) - x(b.start))}%`, borderColor: b.color, background: b.dashed ? 'transparent' : b.color }}
          >
            <span className="block truncate">{b.title}</span>
          </Tag>
        ))}
        {!blocks.length && <span className="absolute inset-0 flex items-center justify-center px-3 text-center text-[13px] text-[var(--text-2)]">{quiet}</span>}
        {startOfDay(day).getTime() === startOfDay(now).getTime() && <span className="pointer-events-none absolute -inset-y-0.5 w-0.5 bg-[var(--text)]" style={{ left: `calc(${x(now)}% - 1px)` }} />}
      </div>
      <div className="relative mt-1 h-3.5 text-[10px] text-[var(--text-3)]" aria-hidden>
        {[6, 8, 10, 12, 14, 16, 18, 20, 22].map((h) => (
          <span key={h} className="absolute" style={{ left: `${((h - 6) / 16) * 100}%`, transform: `translateX(${h === 6 ? 0 : h === 22 ? -100 : -50}%)` }}>
            {String(h).padStart(2, '0')}
          </span>
        ))}
      </div>
    </div>
  )
}

/** minutes a day; today in the theme's colour */
export function Bars({ values, labels, highlight }: { values: number[]; labels: string[]; highlight: number }) {
  const top = Math.max(1, ...values)
  return (
    <div className="flex h-[90px] items-stretch gap-2" role="img" aria-label={`Minutes each day: ${values.map(Math.round).join(', ')}`}>
      {values.map((v, i) => (
        <div key={i} className="flex min-w-0 flex-1 flex-col items-center justify-end gap-1">
          <span className="w-full max-w-9 rounded-[5px]" style={{ height: Math.max(3, (v / top) * 70), background: i === highlight ? 'var(--accent)' : 'color-mix(in srgb, var(--accent) 32%, transparent)' }} />
          <span className={cx('text-[10px]', i === highlight ? 'font-semibold text-[var(--text)]' : 'text-[var(--text-3)]')}>{labels[i]}</span>
        </div>
      ))}
    </div>
  )
}

export function Ring({ value, label }: { value: number; label: string }) {
  const r = 70
  const c = 2 * Math.PI * r
  return (
    <div className="relative h-[150px] w-[150px]">
      <svg width="150" height="150" viewBox="0 0 150 150" className="-rotate-90" aria-hidden>
        <circle cx="75" cy="75" r={r} fill="none" stroke="var(--hover)" strokeWidth="9" />
        <circle cx="75" cy="75" r={r} fill="none" stroke="var(--accent)" strokeWidth="9" strokeLinecap="round" strokeDasharray={c} strokeDashoffset={c * (1 - Math.max(0, Math.min(1, value)))} />
      </svg>
      <div className="absolute inset-0 flex items-center justify-center text-[30px] font-bold tabular-nums">{label}</div>
    </div>
  )
}
