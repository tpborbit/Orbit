/* The Planner's day, as on the iPad (ShellDay.swift): the hours 06:00–24:00, task blocks you hold and drag (their
 * bottom edge changes how long; 15-minute steps), events, focus you did, a line for now. Tap an empty hour to plan. */
import { useEffect, useRef, useState } from 'react'
import { format } from 'date-fns'
import { cx } from '../../lib/util'

export const FIRST_HOUR = 6
export const HOURS = Array.from({ length: 18 }, (_, i) => i + FIRST_HOUR)
const HOUR_PX = 60
const SNAP_MIN = 15
const MIN_LEN = 15 * 60_000
const HOLD_MS = 250

export type Block = { id: string; kind: 'event' | 'task' | 'focus'; title: string; s: number; e: number; color: string; onClick: (el: HTMLElement) => void; onCommit?: (s: number, e: number) => Promise<unknown>; done?: boolean; fixed?: boolean }

/** side by side where times overlap: each block's column and how many there are beside it */
export function columns(blocks: Block[]): Map<Block, { col: number; of: number }> {
  const out = new Map<Block, { col: number; of: number }>()
  const sorted = [...blocks].sort((a, b) => a.s - b.s || b.e - a.e)
  let group: Block[] = []
  let ends: number[] = []
  let until = -Infinity
  const close = () => {
    for (const b of group) out.get(b)!.of = ends.length
    group = []
    ends = []
  }
  for (const b of sorted) {
    if (b.s >= until) close()
    let col = ends.findIndex((e) => e <= b.s)
    if (col < 0) col = ends.length
    ends[col] = b.e
    out.set(b, { col, of: 1 })
    group.push(b)
    until = Math.max(until, b.e)
  }
  close()
  return out
}

export function DaySchedule({ blocks, dayStart, now, onTapTime, gridRef }: { blocks: Block[]; dayStart: number; now: number; onTapTime: (t: number) => void; gridRef: React.RefObject<HTMLDivElement | null> }) {
  const cols = columns(blocks)
  const nowTop = ((now - dayStart) / 3_600_000 - FIRST_HOUR) * HOUR_PX
  return (
    <div className="relative mt-2 mb-3 pl-14">
      <div
        ref={gridRef}
        className="relative"
        data-testid="day-grid"
        style={{ height: HOURS.length * HOUR_PX }}
        onClick={(e) => {
          if (e.target !== e.currentTarget && !(e.target as HTMLElement).dataset.line) return
          onTapTime(timeAt(dayStart, e.clientY - e.currentTarget.getBoundingClientRect().top - HOUR_PX / 4))
        }}
      >
        {HOURS.map((h, i) => (
          <div key={h} data-line className="absolute inset-x-0 border-t border-[var(--separator)]" style={{ top: i * HOUR_PX, height: HOUR_PX }}>
            <span className="absolute -left-14 -translate-y-1/2 text-[11px] text-[var(--text-3)] tabular-nums">{String(h).padStart(2, '0')}:00</span>
          </div>
        ))}
        {blocks.map((b) => (
          <ScheduleBlock key={b.kind + b.id + b.s} block={b} dayStart={dayStart} place={cols.get(b)!} />
        ))}
        {nowTop >= 0 && nowTop <= HOURS.length * HOUR_PX && (
          <div className="pointer-events-none absolute inset-x-0 z-10 flex items-center" style={{ top: nowTop }} data-testid="now-line">
            <span className="-ml-1 h-2 w-2 rounded-full bg-[var(--accent)]" />
            <span className="h-px flex-1 bg-[var(--accent)]" />
          </div>
        )}
      </div>
    </div>
  )
}

/** the time at a height of the grid, on the quarter hour */
export function timeAt(dayStart: number, y: number): number {
  const mins = FIRST_HOUR * 60 + Math.round(((y / HOUR_PX) * 60) / SNAP_MIN) * SNAP_MIN
  return dayStart + Math.max(FIRST_HOUR * 60, Math.min(24 * 60 - SNAP_MIN, mins)) * 60_000
}

/**
 * A box on the day schedule. Tap to open it. Press and hold, then drag to move it;
 * hold the top or bottom edge and drag to change the start or end (15-minute steps).
 */
function ScheduleBlock({ block: b, dayStart, place }: { block: Block; dayStart: number; place: { col: number; of: number } }) {
  const [live, setLive] = useState<{ s: number; e: number } | null>(null)
  const liveRef = useRef(live)
  liveRef.current = live
  const hold = useRef<{ timer: ReturnType<typeof setTimeout>; sx: number; sy: number; id: number } | null>(null)
  const drag = useRef<{ mode: 'move' | 'start' | 'end'; y0: number; s0: number; e0: number; scroll0: number; scroller: HTMLElement | null } | null>(null)
  const suppress = useRef(false)
  const el = useRef<HTMLButtonElement>(null)

  // while dragging, the page must not scroll under the finger
  useEffect(() => {
    const node = el.current
    if (!node) return
    const block = (e: TouchEvent) => drag.current && e.preventDefault()
    node.addEventListener('touchmove', block, { passive: false })
    return () => node.removeEventListener('touchmove', block)
  }, [])

  const s = live?.s ?? b.s
  const e = live?.e ?? b.e
  const top = ((s - dayStart) / 3_600_000 - HOURS[0]) * HOUR_PX
  const h = Math.max(22, ((e - s) / 3_600_000) * HOUR_PX - 2)
  if (top + h < 0 || top > HOURS.length * HOUR_PX) return null

  const minT = dayStart + HOURS[0] * 3_600_000
  const maxT = dayStart + (HOURS[HOURS.length - 1] + 1) * 3_600_000
  const snap = (t: number) => dayStart + Math.round((t - dayStart) / (SNAP_MIN * 60_000)) * SNAP_MIN * 60_000
  const scrollerOf = (n: HTMLElement | null): HTMLElement | null => {
    for (let p = n?.parentElement ?? null; p; p = p.parentElement) {
      const oy = getComputedStyle(p).overflowY
      if ((oy === 'auto' || oy === 'scroll') && p.scrollHeight > p.clientHeight) return p
    }
    return (document.scrollingElement as HTMLElement | null) ?? null
  }

  const onDown = (ev: React.PointerEvent<HTMLButtonElement>) => {
    if (ev.button > 0 || b.fixed) return
    const r = ev.currentTarget.getBoundingClientRect()
    const edge = Math.min(14, r.height / 4)
    const mode: 'move' | 'start' | 'end' = r.bottom - ev.clientY < edge ? 'end' : ev.clientY - r.top < edge ? 'start' : 'move'
    const id = ev.pointerId
    const target = ev.currentTarget
    const y0 = ev.clientY
    hold.current = {
      id,
      sx: ev.clientX,
      sy: ev.clientY,
      timer: setTimeout(() => {
        hold.current = null
        const scroller = scrollerOf(target)
        drag.current = { mode, y0, s0: b.s, e0: b.e, scroll0: scroller?.scrollTop ?? 0, scroller }
        try {
          target.setPointerCapture(id)
        } catch {
          /* ignore */
        }
        navigator.vibrate?.(10)
        setLive({ s: b.s, e: b.e })
      }, HOLD_MS),
    }
  }
  const onMove = (ev: React.PointerEvent) => {
    const hd = hold.current
    if (hd && Math.hypot(ev.clientX - hd.sx, ev.clientY - hd.sy) > 8) {
      clearTimeout(hd.timer) // moved before the hold finished: it's a scroll
      hold.current = null
    }
    const d = drag.current
    if (!d) return
    // keep scrolling when dragging near the top/bottom of the screen
    const vh = window.innerHeight
    if (d.scroller) {
      if (ev.clientY < 90) d.scroller.scrollTop -= 12
      else if (ev.clientY > vh - 90) d.scroller.scrollTop += 12
    }
    const dy = ev.clientY - d.y0 + ((d.scroller?.scrollTop ?? 0) - d.scroll0)
    const dt = (dy / HOUR_PX) * 3_600_000
    let ns = d.s0
    let ne = d.e0
    if (d.mode === 'move') {
      const len = d.e0 - d.s0
      ns = Math.min(Math.max(minT, snap(d.s0 + dt)), maxT - len)
      ne = ns + len
    } else if (d.mode === 'start') ns = Math.min(Math.max(minT, snap(d.s0 + dt)), d.e0 - MIN_LEN)
    else ne = Math.max(Math.min(maxT, snap(d.e0 + dt)), d.s0 + MIN_LEN)
    const cur = liveRef.current
    if (!cur || cur.s !== ns || cur.e !== ne) setLive({ s: ns, e: ne })
  }
  const onUp = () => {
    if (hold.current) {
      clearTimeout(hold.current.timer)
      hold.current = null
    }
    const d = drag.current
    if (!d) return
    drag.current = null
    suppress.current = true
    setTimeout(() => (suppress.current = false), 60)
    const l = liveRef.current
    if (l && b.onCommit && (l.s !== b.s || l.e !== b.e)) void b.onCommit(l.s, l.e).finally(() => setLive(null))
    else setLive(null)
  }

  const dragging = !!live
  return (
    <button
      ref={el}
      onClick={(ev) => {
        ev.stopPropagation()
        if (!suppress.current) b.onClick(ev.currentTarget)
      }}
      onPointerDown={onDown}
      onPointerMove={onMove}
      onPointerUp={onUp}
      onPointerCancel={onUp}
      onContextMenu={(ev) => ev.preventDefault()}
      data-testid="schedule-block"
      aria-label={`${b.title}, ${format(s, 'HH:mm')} to ${format(e, 'HH:mm')}${b.fixed ? '' : '. Hold and drag to change the time.'}`}
      className={cx(
        'absolute overflow-hidden rounded-[8px] border-l-4 px-2 py-0.5 text-left text-[12px] font-medium select-none [-webkit-touch-callout:none]',
        b.kind === 'focus' && 'opacity-80',
        dragging ? 'z-20 scale-[1.02] shadow-[0_12px_30px_rgba(0,0,0,0.25)] ring-2 ring-[var(--accent)]' : 'transition-[top,height] duration-150',
      )}
      style={{
        top: Math.max(0, top),
        height: h,
        left: `calc(${(place.col / place.of) * 100}% + 3px)`,
        width: `calc(${100 / place.of}% - 5px)`,
        borderColor: b.color,
        background: `color-mix(in srgb, ${b.color} 20%, var(--bg))`,
      }}
    >
      <span className={cx('block truncate', b.done && 'line-through opacity-60')}>
        {b.kind === 'focus' ? '◉ ' : ''}
        {b.title}
      </span>
      <span className={cx('block truncate opacity-75', dragging && 'font-semibold opacity-100')} data-testid="schedule-block-time">
        {format(s, 'HH:mm')}–{format(e, 'HH:mm')}
      </span>
      {!b.fixed && <span className="pointer-events-none absolute inset-x-0 bottom-0.5 mx-auto h-1 w-8 rounded-full bg-[var(--text-3)] opacity-40" />}
    </button>
  )
}
