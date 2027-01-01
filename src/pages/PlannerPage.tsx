/* Planner, as on the iPhone and iPad (Shell/ShellPlanner.swift): a day you plan by dragging (your tasks as blocks,
 * events, focus), the week as timelines, or the month as a grid. Tap a day in the week or month to plan it. */
import { useEffect, useRef, useState, type ReactNode } from 'react'
import { useNavigate, useSearchParams } from 'react-router-dom'
import { useLiveQuery } from 'dexie-react-hooks'
import { addDays, addMonths, addWeeks, format, isSameMonth, startOfDay, startOfMonth, startOfWeek } from 'date-fns'
import { Check, ChevronLeft, ChevronRight, GripVertical, LayoutGrid, Plus, SquarePen } from 'lucide-react'
import { db } from '../db/db'
import { createTask, setTaskDone, updateTask } from '../db/repo'
import type { Task } from '../db/types'
import { movePlannerEvent, usePlannerEvents, type PlannerEvent } from '../features/calendar/events'
import { EventSheet } from '../features/calendar/EventSheet'
import { DaySchedule, timeAt, type Block } from '../features/planner/DaySchedule'
import { Timeline, type DayBlock } from '../features/today/views'
import { askText, openMenu, PaperAdd, PaperButton, PaperCard, PaperHeader, PaperHint, PaperPage, PaperSection, PaperSegmented } from '../app/paper'
import { useContainerWidth } from '../features/planner/useContainerWidth'
import { getDayNotebook } from '../features/nativeShell/nativeShell'
import { parseTaskEntry } from '../features/tasks/quickEntry'
import { useFocus } from '../stores/focus'
import { PageThumb } from '../pdf/PageThumb'
import { toast } from '../components/glass/toast'
import { cx, fromDateKey, toDateKey } from '../lib/util'

type View = 'day' | 'week' | 'month'
const monday = (d: Date) => startOfWeek(d, { weekStartsOn: 1 })
const minutes = (ms: number) => {
  const m = Math.floor(ms / 60000)
  return m >= 60 ? `${Math.floor(m / 60)}h ${m % 60}m` : `${m}m`
}
const lengthOf = (t: Task) => Math.max(15, t.estimateMinutes || 30) * 60000

export function PlannerPage() {
  const [params, setParams] = useSearchParams()
  const date = params.get('date') ?? toDateKey()
  const view = (params.get('view') as View) ?? 'day'
  const go = (p: { date?: string; view?: View }) => setParams({ date: p.date ?? date, view: p.view ?? view }, { replace: true })
  const d = fromDateKey(date)
  const shift = (n: number) => go({ date: toDateKey(view === 'day' ? addDays(d, n) : view === 'week' ? addWeeks(d, n) : addMonths(d, n)) })
  const [event, setEvent] = useState<{ event: PlannerEvent | null; start: number } | null>(null)
  const planners = useLiveQuery(() => db.documents.filter((x) => x.isPlanner).toArray(), []) ?? []
  const nav = useNavigate()
  const ws = monday(d)
  const eyebrow = view === 'day' ? format(d, 'EEEE d MMMM yyyy') : view === 'week' ? `${format(ws, 'd MMM')} – ${format(addDays(ws, 6), 'd MMM yyyy')}` : format(d, 'MMMM yyyy')
  const addEvent = () => {
    const today = date === toDateKey()
    const base = today ? new Date(Date.now() + 3_600_000) : new Date(startOfDay(d).getTime() + 9 * 3_600_000)
    base.setMinutes(0, 0, 0)
    setEvent({ event: null, start: base.getTime() })
  }
  const openEvent = (e: PlannerEvent) => setEvent({ event: e, start: e.start })
  return (
    <PaperPage>
      <PaperHeader
        title="Planner"
        eyebrow={eyebrow}
        actions={
          <>
            <PaperSegmented
              value={view}
              onChange={(v) => go({ view: v })}
              label="Day, week or month"
              options={[
                { value: 'day', label: 'Day' },
                { value: 'week', label: 'Week' },
                { value: 'month', label: 'Month' },
              ]}
            />
            <span className="flex gap-1">
              <PaperButton square aria-label={`Previous ${view}`} icon={<ChevronLeft size={18} />} onClick={() => shift(-1)} />
              <PaperButton onClick={() => go({ date: toDateKey() })} data-testid="planner-current">
                Today
              </PaperButton>
              <PaperButton square aria-label={`Next ${view}`} icon={<ChevronRight size={18} />} onClick={() => shift(1)} />
            </span>
            <PaperButton variant="primary" icon={<Plus size={16} />} onClick={addEvent}>
              Add event
            </PaperButton>
          </>
        }
      />
      {view === 'day' && <DayView date={date} onGo={(k) => go({ date: k })} onEvent={openEvent} />}
      {view === 'week' && <WeekView date={date} onPick={(k) => go({ date: k, view: 'day' })} />}
      {view === 'month' && <MonthView date={date} onPick={(k) => go({ date: k, view: 'day' })} onEvent={openEvent} />}
      {planners.length > 0 && (
        <PaperSection title="My PDF planners">
          <div className="no-scrollbar flex gap-4 overflow-x-auto pb-2">
            {planners.map((p) => {
              const last = p.pages.find((x) => x.id === p.lastPageId) ?? p.pages[0]
              return (
                <button key={p.id} type="button" onClick={() => nav(`/doc/${p.id}`)} className="w-32 shrink-0 text-left">
                  {last && <PageThumb doc={p} page={last} className="w-full overflow-hidden rounded-md border border-[var(--separator)]" />}
                  <div className="mt-1 truncate text-[13px] font-medium">{p.title}</div>
                </button>
              )
            })}
          </div>
        </PaperSection>
      )}
      {event && <EventSheet event={event.event} start={event.start} onClose={() => setEvent(null)} />}
    </PaperPage>
  )
}

/** what happened and what's planned on a day, for the little timelines */
function blocksOf(key: string, tasks: Task[], sessions: Array<{ date: string; mode: string; startedAt: number; endedAt: number; taskId?: string }>, events: PlannerEvent[]): DayBlock[] {
  return [
    ...sessions.filter((s) => s.date === key && s.mode === 'focus').map((s) => ({ start: s.startedAt, end: s.endedAt, color: 'var(--accent)', dashed: false, title: tasks.find((t) => t.id === s.taskId)?.title ?? 'Focus' })),
    ...events.filter((e) => !e.allDay).map((e) => ({ start: e.start, end: e.end, color: e.color || 'var(--text-3)', dashed: true, title: e.title })),
    ...tasks.filter((t) => t.scheduledStart && toDateKey(new Date(t.scheduledStart)) === key).map((t) => ({ start: t.scheduledStart!, end: t.scheduledStart! + Math.max(30, t.estimateMinutes ?? 0) * 60000, color: 'var(--accent-text)', dashed: true, title: t.title })),
  ]
}

/* -------------------------------- Day -------------------------------- */

function DayView({ date, onGo, onEvent }: { date: string; onGo: (k: string) => void; onEvent: (e: PlannerEvent) => void }) {
  const nav = useNavigate()
  const now = useFocus((s) => s.now)
  const d0 = startOfDay(fromDateKey(date)).getTime()
  const d1 = d0 + 86_400_000
  const tasks = useLiveQuery(() => db.tasks.toArray(), []) ?? []
  const projects = useLiveQuery(() => db.projects.toArray(), []) ?? []
  const events = usePlannerEvents(d0, d1)
  const sessions = useLiveQuery(() => db.focusSessions.where('date').equals(date).toArray(), [date]) ?? []
  const plan = useLiveQuery(() => db.dayPlans.get(date), [date])
  const habits = useLiveQuery(() => db.habits.filter((h) => !h.archived).toArray(), []) ?? []
  const logs = useLiveQuery(() => db.habitLogs.where('date').equals(date).toArray(), [date]) ?? []
  const linked = useLiveQuery(() => db.documents.where('linkedDate').equals(date).toArray(), [date]) ?? []
  const [ref, width] = useContainerWidth()
  const grid = useRef<HTMLDivElement>(null)
  const today = toDateKey()
  const colour = (id?: string) => projects.find((p) => p.id === id)?.color ?? 'var(--accent)'
  const live = tasks.filter((t) => t.status !== 'cancelled')
  const scheduled = live.filter((t) => t.scheduledStart !== undefined && t.scheduledStart >= d0 && t.scheduledStart < d1)
  const todo = live.filter((t) => t.status !== 'done' && !t.scheduledStart && (t.dueDate === date || (date === today && !!t.dueDate && t.dueDate < date))).slice(0, 30)
  const allDay = events.filter((e) => e.allDay)

  const planTask = (t: Task, start: number) => updateTask(t.id, { scheduledStart: start, estimateMinutes: t.estimateMinutes || 30, dueDate: toDateKey(new Date(start)) })
  /** the next free half hour from now (today) or 08:00 */
  const nextFree = (t: Task) => {
    const busy = [...scheduled.map((x) => [x.scheduledStart!, x.scheduledStart! + lengthOf(x)]), ...events.filter((e) => !e.allDay).map((e) => [e.start, e.end])]
    const HALF = 1_800_000
    let at = date === today ? d0 + Math.ceil((Date.now() - d0) / HALF) * HALF : d0 + 8 * 3_600_000
    const end = d0 + 23 * 3_600_000
    while (at < end && busy.some(([s, e]) => s < at + lengthOf(t) && e > at)) at += HALF
    return Math.min(at, d1 - HALF)
  }
  const tapTask = (t: Task) => {
    const at = nextFree(t)
    void planTask(t, at)
    toast(`Planned at ${format(at, 'HH:mm')}`, 'success')
  }

  const blocks: Block[] = [
    ...scheduled.map((t): Block => ({
      id: t.id,
      kind: 'task',
      title: t.title,
      s: t.scheduledStart!,
      e: t.scheduledStart! + lengthOf(t),
      color: colour(t.projectId),
      done: t.status === 'done',
      onCommit: (s, e) => updateTask(t.id, { scheduledStart: s, estimateMinutes: Math.round((e - s) / 60000), dueDate: toDateKey(new Date(s)) }),
      onClick: (el) =>
        openMenu(
          el,
          [
            { label: t.status === 'done' ? 'Not done' : 'Mark done', onClick: () => void setTaskDone(t.id, t.status !== 'done') },
            {
              label: 'Focus on this',
              onClick: () => {
                useFocus.getState().setLink({ taskId: t.id, projectId: t.projectId, subject: t.subject })
                useFocus.getState().start()
                nav('/focus')
              },
            },
            { label: 'Remove from the day', onClick: () => void db.tasks.update(t.id, { scheduledStart: undefined, updatedAt: new Date().toISOString() }) },
          ],
          t.title,
        ),
    })),
    ...events
      .filter((e) => !e.allDay)
      .map((e): Block => {
        const editable = !e.ext || e.ext.editable
        return {
          id: e.id,
          kind: 'event',
          title: e.title,
          s: Math.max(d0, e.start),
          e: Math.min(d1, e.end),
          color: e.color || '#8e8e93',
          fixed: !editable,
          onClick: () => onEvent(e),
          onCommit: (s, end) => movePlannerEvent(e, s, end).catch((err) => toast(err instanceof Error ? err.message : 'Couldn’t move the event.', 'error')),
        }
      }),
    ...sessions.filter((s) => s.mode === 'focus').map((s): Block => ({ id: s.id, kind: 'focus', title: tasks.find((t) => t.id === s.taskId)?.title ?? 'Focus', s: s.startedAt, e: s.startedAt + Math.max(10 * 60000, s.elapsedMs), color: 'var(--accent-text)', fixed: true, onClick: () => {} })),
  ]

  const list = (
    <PaperSection title="To plan">
      <label className="flex min-h-12 items-center justify-between gap-2">
        <span className="whitespace-nowrap text-[13px] font-semibold text-[var(--text-2)]">Go to</span>
        <input type="date" className="pp-field min-h-10 min-w-0" value={date} onChange={(e) => e.target.value && onGo(e.target.value)} aria-label="Go to" />
      </label>
      {!!allDay.length && (
        <div className="flex flex-wrap items-center gap-1 text-[12px] font-medium text-[var(--text-2)]">
          All day:
          {allDay.map((e) => (
            <button key={e.id} type="button" className="min-h-10 rounded-md px-2 text-[var(--text)]" style={{ background: `color-mix(in srgb, ${e.color} 22%, transparent)` }} onClick={() => onEvent(e)} data-testid="planner-event">
              {e.title}
            </button>
          ))}
        </div>
      )}
      {todo.map((t) => (
        <PlanChip key={t.id} task={t} colour={t.projectId ? colour(t.projectId) : undefined} onTap={() => tapTask(t)} onDrop={(y) => void planTask(t, timeAt(d0, y))} grid={grid} />
      ))}
      {!todo.length && <p className="pp-hint">Nothing left to plan. Add a task below, or tap an empty hour.</p>}
      <PaperAdd
        placeholder="Add a task for this day…"
        label="Add a task for this day"
        testid="planner-day-add"
        onAdd={(v) => {
          const q = parseTaskEntry(v)
          if (q.title.trim()) void createTask({ title: q.title.trim(), dueDate: q.dueDate ?? date, ...(q.dueTime ? { dueTime: q.dueTime } : {}), ...(q.recurrence ? { recurrence: q.recurrence } : {}) })
        }}
      />
      <PaperHint>Tap a task to put it in the next free time, or hold and drag it onto the hours. Hold a block to move it; drag its bottom edge to change how long.</PaperHint>
      <PaperButton icon={<SquarePen size={16} />} className="justify-center" onClick={() => void getDayNotebook(date).then((doc) => nav(`/doc/${doc.id}`))} data-testid="open-day-canvas">
        Open the day page
      </PaperButton>
      <OldDayBoard date={date} />
    </PaperSection>
  )
  const extra: ReactNode[] = []
  if (habits.length)
    extra.push(
      <PaperSection key="habits" title="Habits">
        {habits.map((h) => {
          const done = logs.some((l) => l.habitId === h.id)
          return (
            <button
              key={h.id}
              type="button"
              role="checkbox"
              aria-checked={done}
              className="flex min-h-12 items-center gap-3 text-left text-[14px]"
              onClick={() => void (done ? db.habitLogs.delete(`${h.id}:${date}`) : db.habitLogs.put({ id: `${h.id}:${date}`, habitId: h.id, date, createdAt: new Date().toISOString() }))}
            >
              <span className="flex h-6 w-6 items-center justify-center rounded-full border-2 text-white" style={{ borderColor: h.color, background: done ? h.color : 'transparent' }}>
                {done && <Check size={13} />}
              </span>
              {h.name}
            </button>
          )
        })}
      </PaperSection>,
    )
  if (plan?.notes || linked.length)
    extra.push(
      <PaperSection key="notes" title="Notes">
        {plan?.notes && <p className="text-[14px] whitespace-pre-wrap">{plan.notes}</p>}
        {linked.map((x) => (
          <button key={x.id} type="button" className="flex min-h-12 items-center gap-2 text-left text-[14px]" onClick={() => nav(`/doc/${x.id}`)}>
            <LayoutGrid size={16} className="text-[var(--text-2)]" /> {x.title}
          </button>
        ))}
      </PaperSection>,
    )

  return (
    <div ref={ref}>
      <div className={cx(width >= 560 && 'grid grid-cols-[280px_minmax(0,1fr)] items-start gap-4')}>
        <div className="min-w-0">
          {list}
          {extra}
        </div>
        <DaySchedule
          blocks={blocks}
          dayStart={d0}
          now={date === today ? now : -1}
          gridRef={grid}
          onTapTime={(at) =>
            askText({
              title: `Plan at ${format(at, 'HH:mm')}`,
              placeholder: 'Task',
              button: 'Add',
              done: (title) => void createTask({ title, dueDate: toDateKey(new Date(at)), scheduledStart: at, estimateMinutes: 30 }),
            })
          }
        />
      </div>
    </div>
  )
}

/** a day canvas made before the day page: still a tap away */
function OldDayBoard({ date }: { date: string }) {
  const nav = useNavigate()
  const board = useLiveQuery(() => db.boards.filter((b) => b.plannerDate === date).first(), [date])
  if (!board) return null
  return (
    <PaperButton variant="quiet" className="justify-center" onClick={() => nav(`/board/${board.id}`)}>
      This day’s board
    </PaperButton>
  )
}

/** a task waiting for a time: tap for the next free slot, or hold and drag it onto the hours; the circle ticks it */
function PlanChip({ task, colour, onTap, onDrop, grid }: { task: Task; colour?: string; onTap: () => void; onDrop: (y: number) => void; grid: React.RefObject<HTMLDivElement | null> }) {
  const [drag, setDrag] = useState<{ x: number; y: number; w: number } | null>(null)
  const state = useRef<{ timer: number; x: number; y: number; on: boolean }>({ timer: 0, x: 0, y: 0, on: false })
  const el = useRef<HTMLDivElement>(null)
  useEffect(() => {
    // while dragging, the page must not scroll under the finger
    const node = el.current
    const block = (e: TouchEvent) => state.current.on && e.preventDefault()
    node?.addEventListener('touchmove', block, { passive: false })
    return () => {
      node?.removeEventListener('touchmove', block)
      window.clearTimeout(state.current.timer)
    }
  }, [])
  const end = (y?: number) => {
    window.clearTimeout(state.current.timer)
    if (state.current.on && y !== undefined && grid.current) {
      const r = grid.current.getBoundingClientRect()
      if (y >= r.top && y <= r.bottom) onDrop(y - r.top - 16)
    }
    setDrag(null)
    // (the click that follows a drag plans nothing)
    setTimeout(() => (state.current.on = false), 60)
  }
  return (
    <div ref={el} className="relative flex min-h-12 items-center rounded-[10px] bg-[var(--hover)]" style={{ opacity: drag ? 0.4 : 1 }}>
      {colour && <span className="absolute inset-y-1.5 left-[3px] w-1 rounded-full" style={{ background: colour }} />}
      <button
        type="button"
        className="flex min-h-12 min-w-0 flex-1 items-center gap-2 py-2 pl-3 text-left select-none [-webkit-touch-callout:none]"
        aria-label={`${task.title}, hold and drag onto the day`}
        onContextMenu={(e) => e.preventDefault()}
        onPointerDown={(e) => {
          const target = e.currentTarget
          const { pointerId, clientX, clientY } = e
          state.current = { x: clientX, y: clientY, on: false, timer: window.setTimeout(() => {
            state.current.on = true
            try {
              target.setPointerCapture(pointerId)
            } catch {
              /* lifted already */
            }
            navigator.vibrate?.(10)
            setDrag({ x: clientX, y: clientY, w: target.offsetWidth })
          }, 250) }
        }}
        onPointerMove={(e) => {
          const s = state.current
          if (!s.on) {
            if (Math.hypot(e.clientX - s.x, e.clientY - s.y) > 8) window.clearTimeout(s.timer)
            return
          }
          // near the top or bottom: scroll the page
          const main = target(e.currentTarget)
          if (e.clientY > window.innerHeight - 100) main.scrollTop += 12
          if (e.clientY < 120) main.scrollTop -= 12
          setDrag((d) => d && { ...d, x: e.clientX, y: e.clientY })
        }}
        onPointerUp={(e) => end(e.clientY)}
        onPointerCancel={() => end()}
        onClick={() => !state.current.on && onTap()}
      >
        <GripVertical size={16} className="shrink-0 text-[var(--text-3)]" />
        <span className="line-clamp-2 text-[14px] font-medium">{task.title}</span>
      </button>
      <button type="button" className="pp-tick" aria-label={`Mark ${task.title} done`} onClick={() => void setTaskDone(task.id, true)}>
        <span />
      </button>
      {drag && (
        <div className="pointer-events-none fixed z-[200] truncate rounded-[10px] bg-[var(--bg)] px-3 py-3 text-[14px] font-medium shadow-xl" style={{ left: drag.x - drag.w / 2, top: drag.y - 16, width: drag.w }}>
          {task.title}
        </div>
      )}
    </div>
  )
}

/** what scrolls around an element */
function target(n: HTMLElement): HTMLElement {
  for (let p = n.parentElement; p; p = p.parentElement) if (/auto|scroll/.test(getComputedStyle(p).overflowY) && p.scrollHeight > p.clientHeight) return p
  return (document.scrollingElement as HTMLElement | null) ?? document.body
}

/* -------------------------------- Week ------------------------------- */

function WeekView({ date, onPick }: { date: string; onPick: (k: string) => void }) {
  const ws = monday(fromDateKey(date))
  const tasks = useLiveQuery(() => db.tasks.filter((t) => t.status !== 'cancelled').toArray(), []) ?? []
  const events = usePlannerEvents(ws.getTime(), addDays(ws, 7).getTime())
  const sessions = useLiveQuery(() => db.focusSessions.toArray(), []) ?? []
  const today = toDateKey()
  return (
    <>
      {Array.from({ length: 7 }, (_, i) => {
        const day = addDays(ws, i)
        const key = toDateKey(day)
        const d0 = day.getTime()
        const mine = events.filter((e) => e.start < d0 + 86_400_000 && e.end > d0)
        const ms = sessions.filter((s) => s.date === key && s.mode === 'focus').reduce((n, s) => n + s.elapsedMs, 0)
        const due = tasks.filter((t) => t.dueDate === key)
        const notes = [due.length ? `${due.filter((t) => t.status === 'done').length}/${due.length} tasks` : '', mine.slice(0, 3).map((e) => e.title).join(', ')].filter(Boolean).join(' · ')
        return (
          <PaperCard key={key} onClick={() => onPick(key)} label={format(day, 'EEEE d MMMM')} testid="week-day">
            <div className={cx('flex items-baseline gap-2', key === today && 'text-[var(--accent-text)]')}>
              <span className="text-[16px] font-bold">{format(day, 'EEE d')}</span>
              <span className="text-[14px] font-medium text-[var(--text-2)]">{ms ? minutes(ms) : ''}</span>
              <span className="min-w-0 flex-1 truncate text-right text-[12px] text-[var(--text-2)]">{notes}</span>
            </div>
            {/* a tap on the week opens that day, where every block is written out */}
            <div className="pointer-events-none mt-2">
              <Timeline still blocks={blocksOf(key, tasks, sessions, mine)} quiet="" day={d0} now={Date.now()} />
            </div>
          </PaperCard>
        )
      })}
      <div className="flex flex-wrap gap-4 text-[12px] text-[var(--text-2)]">
        <span className="flex items-center gap-1.5">
          <span className="h-2 w-3.5 rounded-[3px] bg-[var(--accent)]" /> Focus done
        </span>
        <span className="flex items-center gap-1.5">
          <span className="h-2 w-3.5 rounded-[3px] border-[1.5px] border-dashed border-[var(--text-2)]" /> Events
        </span>
        <span className="flex items-center gap-1.5">
          <span className="h-2 w-3.5 rounded-[3px] border-[1.5px] border-dashed border-[var(--accent-text)]" /> Planned tasks
        </span>
      </div>
      <PaperHint>Tap a day to plan it</PaperHint>
    </>
  )
}

/* -------------------------------- Month ------------------------------ */

function MonthView({ date, onPick, onEvent }: { date: string; onPick: (k: string) => void; onEvent: (e: PlannerEvent) => void }) {
  const d = fromDateKey(date)
  const start = monday(startOfMonth(d))
  const [ref, width] = useContainerWidth()
  const small = width < 520
  const tasks = useLiveQuery(() => db.tasks.filter((t) => t.status !== 'done' && t.status !== 'cancelled').toArray(), []) ?? []
  const sessions = useLiveQuery(() => db.focusSessions.toArray(), []) ?? []
  const events = usePlannerEvents(start.getTime(), addDays(start, 42).getTime())
  const today = toDateKey()
  return (
    <div ref={ref}>
      <div className={cx('grid grid-cols-7 pb-1 text-[11px] font-semibold text-[var(--text-2)]', small ? 'gap-0.5 text-center' : 'gap-1.5')}>
        {(small ? ['M', 'T', 'W', 'T', 'F', 'S', 'S'] : ['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN']).map((n, i) => (
          <div key={i}>{n}</div>
        ))}
      </div>
      <div className={cx('grid grid-cols-7', small ? 'gap-0.5' : 'gap-1.5')} data-testid="month-grid">
        {Array.from({ length: 42 }, (_, i) => {
          const day = addDays(start, i)
          const key = toDateKey(day)
          const d0 = day.getTime()
          const inMonth = isSameMonth(day, d)
          const mine = events.filter((e) => e.start < d0 + 86_400_000 && e.end > d0)
          const due = tasks.filter((t) => t.dueDate === key)
          const evShown = small ? 0 : Math.min(mine.length, due.length ? 2 : 3)
          const taskShown = small ? 0 : Math.min(due.length, 3 - evShown)
          const more = mine.length - evShown + due.length - taskShown
          const ms = sessions.filter((s) => s.date === key && s.mode === 'focus').reduce((n, s) => n + s.elapsedMs, 0)
          const on = mine.length + due.length
          return (
            <div
              key={key}
              role="button"
              tabIndex={0}
              aria-label={format(day, 'EEEE d MMMM') + (on ? `, ${on} planned` : '')}
              onClick={() => onPick(key)}
              onKeyDown={(e) => e.key === 'Enter' && onPick(key)}
              className={cx('flex min-w-0 flex-col gap-0.5 rounded-[8px] pt-1.5', small ? 'h-12 items-center' : 'min-h-24 px-1.5', inMonth ? 'bg-[var(--hover)]' : 'opacity-55')}
            >
              <span className={cx('flex h-[26px] w-[26px] items-center justify-center rounded-full text-[13px] font-medium', key === today && 'bg-[var(--accent)] font-bold text-[var(--on-accent)]')}>{format(day, 'd')}</span>
              {small ? (
                <span className={cx('h-1.5 w-1.5 rounded-full', more > 0 && 'bg-[var(--accent)]')} />
              ) : (
                <>
                  {mine.slice(0, evShown).map((e) => (
                    <button
                      key={e.id}
                      type="button"
                      className="truncate rounded-[3px] px-1 text-left text-[10px] font-medium"
                      style={{ background: `color-mix(in srgb, ${e.color} 22%, transparent)` }}
                      onClick={(ev) => {
                        ev.stopPropagation()
                        onEvent(e)
                      }}
                      data-testid="planner-event"
                    >
                      {e.title}
                    </button>
                  ))}
                  {due.slice(0, taskShown).map((t) => (
                    <span key={t.id} className="truncate rounded-[3px] border border-[color-mix(in_srgb,var(--accent)_45%,transparent)] px-1 text-[10px] font-medium text-[var(--accent-text)]">
                      ○ {t.title}
                    </span>
                  ))}
                  {more > 0 && <span className="text-[10px] text-[var(--text-2)]">+{more} more</span>}
                  {ms > 0 && <span className="text-[10px] font-semibold text-[var(--accent-text)]">{minutes(ms)}</span>}
                </>
              )}
            </div>
          )
        })}
      </div>
    </div>
  )
}
