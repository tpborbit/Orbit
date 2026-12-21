import { useEffect, useMemo, useRef, useState } from 'react'
import { useNavigate, useSearchParams } from 'react-router-dom'
import { useLiveQuery } from 'dexie-react-hooks'
import {
  addDays,
  addMonths,
  addWeeks,
  endOfMonth,
  endOfWeek,
  format,
  isSameMonth,
  startOfDay,
  startOfMonth,
  startOfWeek,
  isSameDay,
  isSameWeek,
} from 'date-fns'
import { CalendarPlus, ChevronLeft, ChevronRight, LayoutGrid, NotebookPen, Pin, PinOff, Plus, Repeat, Trash2 } from 'lucide-react'
import { db } from '../db/db'
import { getDayBoard } from '../db/repo'
import type { Habit } from '../db/types'
import { ORBIT, deletePlannerEvent, movePlannerEvent, savePlannerEvent, useCalendars, usePlannerEvents, writableTargets, type PlannerEvent } from '../features/calendar/events'
import { Page, PageHeader, Section } from '../components/Page'
import { Field, GlassButton, GlassDialog, GlassPanel, GlassSegmentedControl, confirmDialog, toast } from '../components/glass'
import { TaskRow } from '../features/tasks/TaskRow'
import { useTaskDialog } from '../features/tasks/TaskDialog'
import { PickerDialog } from '../components/Picker'
import { PageThumb } from '../pdf/PageThumb'
import { MODE_LABEL } from '../stores/focus'
import { PROJECT_COLORS, cx, debounce, formatMinutes, fromDateKey, newId, nowIso, toDateKey } from '../lib/util'

type View = 'day' | 'week' | 'month'
const HOURS = Array.from({ length: 18 }, (_, i) => i + 6) // 06:00–23:00
const HOUR_PX = 52

export function PlannerPage() {
  const [params, setParams] = useSearchParams()
  const date = params.get('date') ?? toDateKey()
  const view = (params.get('view') as View) ?? 'day'
  const set = (p: { date?: string; view?: View }) => setParams({ date: p.date ?? date, view: p.view ?? view }, { replace: true })
  const d = fromDateKey(date)
  const step = (n: number) => set({ date: toDateKey(view === 'day' ? addDays(d, n) : view === 'week' ? addWeeks(d, n) : addMonths(d, n)) })
  // middle button: names the day/week/month you're looking at; tap to jump back to today
  const now = new Date()
  const isCurrent = view === 'day' ? isSameDay(d, now) : view === 'week' ? isSameWeek(d, now, { weekStartsOn: 1 }) : isSameMonth(d, now)
  const jumpLabel =
    view === 'day'
      ? isCurrent
        ? 'Today'
        : isSameDay(d, addDays(now, 1))
          ? 'Tomorrow'
          : isSameDay(d, addDays(now, -1))
            ? 'Yesterday'
            : format(d, d.getFullYear() === now.getFullYear() ? 'EEE d MMM' : 'd MMM yyyy')
      : view === 'week'
        ? isCurrent
          ? 'This week'
          : isSameWeek(d, addWeeks(now, 1), { weekStartsOn: 1 })
            ? 'Next week'
            : isSameWeek(d, addWeeks(now, -1), { weekStartsOn: 1 })
              ? 'Last week'
              : `Week of ${format(startOfWeek(d, { weekStartsOn: 1 }), 'd MMM')}`
        : isCurrent
          ? 'This month'
          : format(d, d.getFullYear() === now.getFullYear() ? 'MMMM' : 'MMM yyyy')
  const title = view === 'day' ? format(d, 'EEEE d MMMM yyyy') : view === 'week' ? `Week of ${format(startOfWeek(d, { weekStartsOn: 1 }), 'd MMM yyyy')}` : format(d, 'MMMM yyyy')
  const planners = useLiveQuery(() => db.documents.filter((x) => x.isPlanner).toArray(), []) ?? []
  const tz = Intl.DateTimeFormat().resolvedOptions().timeZone
  const [eventEdit, setEventEdit] = useState<PlannerEvent | 'new' | null>(null)

  return (
    <Page wide>
      <PageHeader
        title="Planner"
        subtitle={`${title} · ${tz}`}
        actions={
          <>
            <GlassButton variant="glass" icon={<CalendarPlus size={17} />} onClick={() => setEventEdit('new')}>
              Event
            </GlassButton>
          </>
        }
      />
      <div className="mb-5 flex flex-wrap items-center gap-2">
        <GlassSegmentedControl value={view} onChange={(v) => set({ view: v })} options={[{ value: 'day', label: 'Day' }, { value: 'week', label: 'Week' }, { value: 'month', label: 'Month' }]} />
        <div className="flex items-center gap-1">
          <GlassButton iconOnly size="sm" variant="glass" aria-label="Previous" icon={<ChevronLeft size={18} />} onClick={() => step(-1)} />
          <GlassButton
            size="sm"
            variant="glass"
            className="min-w-[96px]"
            title={isCurrent ? undefined : 'Back to today'}
            aria-label={isCurrent ? jumpLabel : `${jumpLabel} — back to today`}
            onClick={() => set({ date: toDateKey() })}
            data-testid="planner-current"
          >
            {jumpLabel}
          </GlassButton>
          <GlassButton iconOnly size="sm" variant="glass" aria-label="Next" icon={<ChevronRight size={18} />} onClick={() => step(1)} />
        </div>
        <input type="date" className="field h-9 min-h-9 py-1" value={date} onChange={(e) => e.target.value && set({ date: e.target.value })} aria-label="Go to date" />
      </div>

      {view === 'day' && <DayView date={date} onEditEvent={setEventEdit} />}
      {view === 'week' && <WeekView date={date} onPick={(k) => set({ date: k, view: 'day' })} />}
      {view === 'month' && <MonthView date={date} onPick={(k) => set({ date: k, view: 'day' })} />}

      {planners.length > 0 && (
        <Section title="My PDF planners" className="mt-8">
          <div className="no-scrollbar flex gap-4 overflow-x-auto pb-2">
            {planners.map((p) => (
              <PlannerTile key={p.id} id={p.id} />
            ))}
          </div>
        </Section>
      )}
      {eventEdit && <EventDialog event={eventEdit === 'new' ? null : eventEdit} date={date} onClose={() => setEventEdit(null)} />}
    </Page>
  )
}

function PlannerTile({ id }: { id: string }) {
  const nav = useNavigate()
  const doc = useLiveQuery(() => db.documents.get(id), [id])
  if (!doc) return null
  const last = doc.pages.find((p) => p.id === doc.lastPageId) ?? doc.pages[0]
  return (
    <button onClick={() => nav(`/doc/${doc.id}`)} className="w-32 shrink-0 text-left">
      {last && <PageThumb doc={doc} page={last} className="w-full overflow-hidden rounded-md border border-black/10 shadow-md" />}
      <div className="mt-1 truncate text-[13px] font-medium">{doc.title}</div>
    </button>
  )
}

/* -------------------------------- Day -------------------------------- */

function DayView({ date, onEditEvent }: { date: string; onEditEvent: (e: PlannerEvent | 'new') => void }) {
  const nav = useNavigate()
  const openNew = useTaskDialog((s) => s.openNew)
  const open = useTaskDialog((s) => s.open)
  const start = startOfDay(fromDateKey(date)).getTime()
  const end = start + 86_400_000
  const tasks = useLiveQuery(() => db.tasks.toArray(), []) ?? []
  const projects = useLiveQuery(() => db.projects.toArray(), []) ?? []
  const events = usePlannerEvents(start, end)
  const eventById = new Map(events.map((e) => [e.id, e]))
  const plan = useLiveQuery(() => db.dayPlans.get(date), [date])
  const habits = useLiveQuery(() => db.habits.filter((h) => !h.archived).toArray(), []) ?? []
  const logs = useLiveQuery(() => db.habitLogs.where('date').equals(date).toArray(), [date]) ?? []
  const sessions = useLiveQuery(() => db.focusSessions.where('date').equals(date).toArray(), [date]) ?? []
  const linkedDocs = useLiveQuery(() => db.documents.where('linkedDate').equals(date).toArray(), [date]) ?? []
  const [pickPriority, setPickPriority] = useState(false)
  const [habitsOpen, setHabitsOpen] = useState(false)
  const projectMap = useMemo(() => new Map(projects.map((p) => [p.id, p])), [projects])
  const today = toDateKey()

  const due = tasks.filter((t) => t.dueDate === date && t.status !== 'cancelled')
  const overdue = date === today ? tasks.filter((t) => t.dueDate && t.dueDate < date && (t.status === 'todo' || t.status === 'in_progress')) : []
  const scheduled = tasks.filter((t) => t.scheduledStart !== undefined && t.scheduledStart >= start && t.scheduledStart < end && t.status !== 'cancelled')
  const priorityIds = plan?.priorityTaskIds ?? []
  const priorities = priorityIds.map((id) => tasks.find((t) => t.id === id)).filter(Boolean) as typeof tasks
  const doneLogs = new Set(logs.map((l) => l.habitId))
  const focusMin = sessions.filter((s) => s.mode === 'focus').reduce((a, s) => a + s.elapsedMs, 0) / 60000

  const savePlan = async (patch: { priorityTaskIds?: string[]; notes?: string }) => {
    const cur = (await db.dayPlans.get(date)) ?? { date, priorityTaskIds: [], notes: '', updatedAt: nowIso() }
    await db.dayPlans.put({ ...cur, ...patch, updatedAt: nowIso() })
  }
  const saveNotes = useMemo(() => debounce((notes: string) => void savePlan({ notes }), 500), [date]) // eslint-disable-line react-hooks/exhaustive-deps

  return (
    <div className="grid gap-5 lg:grid-cols-[minmax(0,1fr)_380px]">
      <div>
        <Section title="Schedule" action={<span className="text-[12px] text-[var(--text-2)]">Hold a box to move it · hold its edge to change the time</span>}>
          <GlassPanel className="relative overflow-hidden p-0">
            {events.filter((e) => e.allDay).map((e) => (
              <button key={e.id} onClick={() => onEditEvent(e)} data-testid="planner-event" className="m-2 mb-0 block w-[calc(100%-16px)] rounded-[10px] px-3 py-1.5 text-left text-[13px] font-medium text-white" style={{ background: e.color }}>
                {e.title} · all day
              </button>
            ))}
            <div className="relative my-3 ml-14 border-l hairline" data-testid="day-grid" style={{ height: HOURS.length * HOUR_PX }}>
              {HOURS.map((h, i) => (
                <div key={h} className="absolute inset-x-0 border-t hairline" style={{ top: i * HOUR_PX }}>
                  <span className="absolute -left-12 -translate-y-1/2 text-[11px] tabular-nums text-[var(--text-3)]">{String(h).padStart(2, '0')}:00</span>
                </div>
              ))}
              {date === today && <NowLine />}
              {[
                ...events.filter((e) => !e.allDay).map((e) => ({ id: e.id, kind: 'event' as const, title: e.title, s: e.start, e: e.end, color: e.color, onClick: () => onEditEvent(e) })),
                ...scheduled.map((t) => ({
                  id: t.id,
                  kind: 'task' as const,
                  title: t.title,
                  s: t.scheduledStart!,
                  e: t.scheduledStart! + (t.estimateMinutes ?? 30) * 60000,
                  color: t.projectId ? projectMap.get(t.projectId)?.color ?? '#5e5ce6' : '#5e5ce6',
                  onClick: () => open(t.id),
                  done: t.status === 'done',
                })),
              ].map((b) => (
                <ScheduleBlock
                  key={b.kind + b.id}
                  block={b}
                  dayStart={start}
                  onCommit={async (s, e) => {
                    if (b.kind === 'event') {
                      const ev = eventById.get(b.id)
                      if (!ev) return
                      if (ev.ext && !ev.ext.editable) return toast(ev.ext.recurring ? 'Repeating events: change the time in your calendar app.' : 'This calendar is read-only.', 'error')
                      try {
                        await movePlannerEvent(ev, s, e)
                      } catch (err) {
                        return toast(err instanceof Error ? err.message : 'Couldn’t move the event.', 'error')
                      }
                    } else await db.tasks.update(b.id, { scheduledStart: s, estimateMinutes: Math.round((e - s) / 60000), updatedAt: nowIso() })
                    toast(`${b.title}: ${format(s, 'HH:mm')}–${format(e, 'HH:mm')}`, 'success')
                  }}
                />
              ))}
            </div>
          </GlassPanel>
          <div className="mt-2 flex flex-wrap gap-2">
            <GlassButton size="sm" variant="glass" icon={<CalendarPlus size={15} />} onClick={() => onEditEvent('new')}>
              Add event
            </GlassButton>
            <GlassButton size="sm" variant="glass" icon={<Plus size={15} />} onClick={() => openNew({ scheduledStart: start + 9 * 3_600_000, estimateMinutes: 60 })}>
              Schedule a task block
            </GlassButton>
          </div>
        </Section>
      </div>

      <div>
        <GlassButton
          variant="primary"
          className="mb-5 w-full"
          icon={<LayoutGrid size={18} />}
          onClick={async () => {
            const b = await getDayBoard(date)
            nav(`/board/${b.id}`)
          }}
          data-testid="open-day-canvas"
        >
          Open this day’s canvas
        </GlassButton>

        <Section
          title="Top priorities"
          action={
            <GlassButton size="sm" variant="ghost" icon={<Pin size={14} />} onClick={() => setPickPriority(true)} disabled={priorityIds.length >= 5}>
              Pin task
            </GlassButton>
          }
        >
          <GlassPanel className="p-2">
            {!priorities.length && <div className="px-2 py-3 text-[13px] text-[var(--text-2)]">Pin up to 5 tasks that matter most today.</div>}
            {priorities.map((t) => (
              <div key={t.id} className="flex items-center">
                <div className="min-w-0 flex-1">
                  <TaskRow task={t} project={t.projectId ? projectMap.get(t.projectId) : undefined} compact />
                </div>
                <GlassButton iconOnly size="sm" aria-label="Unpin" icon={<PinOff size={14} />} onClick={() => void savePlan({ priorityTaskIds: priorityIds.filter((x) => x !== t.id) })} />
              </div>
            ))}
          </GlassPanel>
        </Section>

        <Section title={`Due ${date === today ? 'today' : format(fromDateKey(date), 'd MMM')}`} action={<GlassButton size="sm" variant="ghost" icon={<Plus size={14} />} onClick={() => openNew({ dueDate: date })}>Task</GlassButton>}>
          <GlassPanel className="p-2">
            {!due.length && !overdue.length && <div className="px-2 py-3 text-[13px] text-[var(--text-2)]">No deadlines.</div>}
            {overdue.map((t) => (
              <TaskRow key={t.id} task={t} project={t.projectId ? projectMap.get(t.projectId) : undefined} />
            ))}
            {due.map((t) => (
              <TaskRow key={t.id} task={t} project={t.projectId ? projectMap.get(t.projectId) : undefined} />
            ))}
          </GlassPanel>
        </Section>

        <Section title="Habits" action={<GlassButton size="sm" variant="ghost" icon={<Repeat size={14} />} onClick={() => setHabitsOpen(true)}>Manage</GlassButton>}>
          <GlassPanel className="p-2">
            {!habits.length && <div className="px-2 py-3 text-[13px] text-[var(--text-2)]">No habits yet.</div>}
            {habits.map((h) => {
              const done = doneLogs.has(h.id)
              return (
                <button
                  key={h.id}
                  onClick={async () => {
                    const id = `${h.id}:${date}`
                    if (done) await db.habitLogs.delete(id)
                    else await db.habitLogs.put({ id, habitId: h.id, date, createdAt: nowIso() })
                  }}
                  className="glass-control flex h-11 w-full items-center gap-3 rounded-[12px] px-3 text-left text-[14px]"
                  role="checkbox"
                  aria-checked={done}
                >
                  <span className={cx('flex h-6 w-6 items-center justify-center rounded-full border-2', done && 'anim-check')} style={{ borderColor: h.color, background: done ? h.color : 'transparent' }}>
                    {done && <span className="text-[12px] text-white">✓</span>}
                  </span>
                  {h.name}
                </button>
              )
            })}
          </GlassPanel>
        </Section>

        <Section title="Notes">
          <textarea key={date} className="field min-h-28 w-full" defaultValue={plan?.notes ?? ''} placeholder="Typed notes for this day" onChange={(e) => saveNotes(e.target.value)} onBlur={() => saveNotes.flush()} aria-label="Day notes" />
        </Section>

        <Section title="Focus" action={<span className="text-[13px] text-[var(--text-2)]">{formatMinutes(focusMin)}</span>}>
          <GlassPanel className="p-3 text-[13px]">
            {!sessions.length ? (
              <span className="text-[var(--text-2)]">No focus sessions.</span>
            ) : (
              sessions
                .sort((a, b) => a.startedAt - b.startedAt)
                .map((s) => (
                  <div key={s.id} className="flex justify-between py-0.5">
                    <span>
                      {format(s.startedAt, 'HH:mm')} · {MODE_LABEL[s.mode]}
                      {s.taskId ? ` · ${tasks.find((t) => t.id === s.taskId)?.title ?? ''}` : ''}
                    </span>
                    <span className="tabular-nums">{formatMinutes(s.elapsedMs / 60000)}</span>
                  </div>
                ))
            )}
          </GlassPanel>
        </Section>

        {linkedDocs.length > 0 && (
          <Section title="Linked documents">
            <GlassPanel className="p-2">
              {linkedDocs.map((d) => (
                <button key={d.id} onClick={() => nav(`/doc/${d.id}`)} className="glass-control flex h-10 w-full items-center gap-2 rounded-[10px] px-2 text-[14px]">
                  <NotebookPen size={16} className="text-[var(--text-2)]" /> {d.title}
                </button>
              ))}
            </GlassPanel>
          </Section>
        )}
      </div>

      <PickerDialog
        open={pickPriority}
        title="Pin a priority task"
        items={tasks.filter((t) => (t.status === 'todo' || t.status === 'in_progress') && !priorityIds.includes(t.id)).map((t) => ({ id: t.id, title: t.title, subtitle: t.dueDate ? `Due ${t.dueDate}` : undefined }))}
        onClose={() => setPickPriority(false)}
        onPick={(id) => {
          setPickPriority(false)
          void savePlan({ priorityTaskIds: [...priorityIds, id] })
        }}
        onCreate={(q) => {
          setPickPriority(false)
          openNew({ title: q, dueDate: date }, (t) => void savePlan({ priorityTaskIds: [...priorityIds, t.id] }))
        }}
        createLabel="New task"
      />
      <HabitsDialog open={habitsOpen} onClose={() => setHabitsOpen(false)} />
    </div>
  )
}

/* ----------------------------- Schedule blocks ----------------------------- */

const SNAP_MIN = 15
const MIN_LEN = 15 * 60_000
const HOLD_MS = 350

type Block = { id: string; kind: 'event' | 'task'; title: string; s: number; e: number; color: string; onClick: () => void; done?: boolean }

/**
 * A box on the day schedule. Tap to open it. Press and hold, then drag to move it;
 * hold the top or bottom edge and drag to change the start or end (15-minute steps).
 */
function ScheduleBlock({ block: b, dayStart, onCommit }: { block: Block; dayStart: number; onCommit: (s: number, e: number) => Promise<void> }) {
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
    if (ev.button > 0) return
    const r = ev.currentTarget.getBoundingClientRect()
    const edge = Math.min(14, r.height / 4)
    const mode: 'move' | 'start' | 'end' = ev.clientY - r.top < edge ? 'start' : r.bottom - ev.clientY < edge ? 'end' : 'move'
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
    if (l && (l.s !== b.s || l.e !== b.e)) void onCommit(l.s, l.e).finally(() => setLive(null))
    else setLive(null)
  }

  const dragging = !!live
  return (
    <button
      ref={el}
      onClick={() => !suppress.current && b.onClick()}
      onPointerDown={onDown}
      onPointerMove={onMove}
      onPointerUp={onUp}
      onPointerCancel={onUp}
      onContextMenu={(ev) => ev.preventDefault()}
      data-testid="schedule-block"
      aria-label={`${b.title}, ${format(s, 'HH:mm')} to ${format(e, 'HH:mm')}. Hold and drag to change the time.`}
      className={cx(
        'group absolute right-2 left-2 overflow-hidden rounded-[10px] px-2.5 py-1 text-left text-[12px] font-medium select-none [-webkit-touch-callout:none]',
        b.kind === 'event' ? 'text-white' : 'border-2 border-dashed',
        dragging ? 'z-20 scale-[1.02] shadow-[0_12px_30px_rgba(0,0,0,0.25)] ring-2 ring-[var(--accent)]' : 'transition-[top,height] duration-150',
      )}
      style={{ top: Math.max(0, top), height: h, background: b.kind === 'event' ? b.color : `${b.color}1f`, borderColor: b.kind === 'task' ? b.color : undefined }}
    >
      <span className={cx('block truncate', b.done && 'line-through opacity-60')}>
        {b.kind === 'task' ? '☐ ' : ''}
        {b.title}
      </span>
      <span className={cx('block opacity-75', dragging && 'font-semibold opacity-100')} data-testid="schedule-block-time">
        {format(s, 'HH:mm')}–{format(e, 'HH:mm')}
        {b.kind === 'task' && !dragging ? ' · scheduled task' : ''}
      </span>
      {/* resize grips (visible on hover / while dragging) */}
      <span className={cx('pointer-events-none absolute inset-x-0 top-0.5 mx-auto h-1 w-8 rounded-full bg-current opacity-0', dragging ? 'opacity-50' : 'group-hover:opacity-30')} />
      <span className={cx('pointer-events-none absolute inset-x-0 bottom-0.5 mx-auto h-1 w-8 rounded-full bg-current opacity-0', dragging ? 'opacity-50' : 'group-hover:opacity-30')} />
    </button>
  )
}

function NowLine() {
  const now = new Date()
  const top = (now.getHours() + now.getMinutes() / 60 - HOURS[0]) * HOUR_PX
  if (top < 0 || top > HOURS.length * HOUR_PX) return null
  return (
    <div className="pointer-events-none absolute inset-x-0 z-10 flex items-center" style={{ top }}>
      <span className="-ml-1 h-2 w-2 rounded-full bg-[var(--danger)]" />
      <span className="h-px flex-1 bg-[var(--danger)]" />
    </div>
  )
}

/* -------------------------------- Week ------------------------------- */

function WeekView({ date, onPick }: { date: string; onPick: (k: string) => void }) {
  const ws = startOfWeek(fromDateKey(date), { weekStartsOn: 1 })
  const days = Array.from({ length: 7 }, (_, i) => addDays(ws, i))
  const from = toDateKey(days[0])
  const to = toDateKey(days[6])
  const tasks = useLiveQuery(() => db.tasks.where('dueDate').between(from, to, true, true).toArray(), [from, to]) ?? []
  const allTasks = useLiveQuery(() => db.tasks.toArray(), []) ?? []
  const s0 = ws.getTime()
  const s1 = addDays(ws, 7).getTime()
  const events = usePlannerEvents(s0, s1)
  const sessions = useLiveQuery(() => db.focusSessions.where('date').between(from, to, true, true).toArray(), [from, to]) ?? []
  const today = toDateKey()
  return (
    <div className="grid grid-cols-1 gap-3 sm:grid-cols-2 lg:grid-cols-7">
      {days.map((d) => {
        const k = toDateKey(d)
        const dTasks = tasks.filter((t) => t.dueDate === k && t.status !== 'cancelled')
        const blocks = allTasks.filter((t) => t.scheduledStart !== undefined && toDateKey(t.scheduledStart) === k)
        const evs = events.filter((e) => toDateKey(e.start) === k)
        const fm = sessions.filter((s) => s.date === k && s.mode === 'focus').reduce((a, s) => a + s.elapsedMs, 0) / 60000
        return (
          <GlassPanel key={k} className={cx('flex min-h-48 flex-col p-3', k === today && 'ring-2 ring-[var(--accent)]')}>
            <button onClick={() => onPick(k)} className="mb-2 text-left">
              <div className="text-[12px] font-semibold text-[var(--text-2)] uppercase">{format(d, 'EEE')}</div>
              <div className="text-[22px] font-semibold">{format(d, 'd')}</div>
            </button>
            <div className="flex flex-1 flex-col gap-1 text-[12px]">
              {evs.map((e) => (
                <div key={e.id} className="truncate rounded-md px-1.5 py-0.5 text-white" style={{ background: e.color }}>
                  {e.allDay ? '' : format(e.start, 'HH:mm') + ' '}
                  {e.title}
                </div>
              ))}
              {blocks.map((t) => (
                <div key={'b' + t.id} className="truncate rounded-md border border-dashed border-[#5e5ce6] px-1.5 py-0.5">
                  {format(t.scheduledStart!, 'HH:mm')} {t.title}
                </div>
              ))}
              {dTasks.map((t) => (
                <div key={t.id} className={cx('truncate', t.status === 'done' && 'text-[var(--text-3)] line-through')}>
                  ◦ {t.title}
                </div>
              ))}
            </div>
            {fm > 0 && <div className="mt-2 text-[11px] text-[var(--text-2)]">⏱ {formatMinutes(fm)}</div>}
          </GlassPanel>
        )
      })}
    </div>
  )
}

/* -------------------------------- Month ------------------------------ */

function MonthView({ date, onPick }: { date: string; onPick: (k: string) => void }) {
  const d = fromDateKey(date)
  const gs = startOfWeek(startOfMonth(d), { weekStartsOn: 1 })
  const ge = endOfWeek(endOfMonth(d), { weekStartsOn: 1 })
  const days: Date[] = []
  for (let x = gs; x <= ge; x = addDays(x, 1)) days.push(x)
  const from = toDateKey(gs)
  const to = toDateKey(ge)
  const tasks = useLiveQuery(() => db.tasks.where('dueDate').between(from, to, true, true).toArray(), [from, to]) ?? []
  const events = usePlannerEvents(gs.getTime(), addDays(ge, 1).getTime())
  const logs = useLiveQuery(() => db.habitLogs.where('date').between(from, to, true, true).toArray(), [from, to]) ?? []
  const today = toDateKey()
  return (
    <GlassPanel className="p-3">
      <div className="mb-1 grid grid-cols-7 text-center text-[11px] font-semibold text-[var(--text-2)] uppercase">
        {['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'].map((x) => (
          <div key={x}>{x}</div>
        ))}
      </div>
      <div className="grid grid-cols-7 gap-1">
        {days.map((x) => {
          const k = toDateKey(x)
          const dt = tasks.filter((t) => t.dueDate === k && t.status !== 'cancelled')
          const open = dt.filter((t) => t.status !== 'done').length
          const ev = events.filter((e) => toDateKey(e.start) === k)
          const hl = logs.filter((l) => l.date === k).length
          return (
            <button
              key={k}
              onClick={() => onPick(k)}
              className={cx('glass-control flex min-h-20 flex-col items-start rounded-[12px] p-1.5 text-left sm:min-h-24', !isSameMonth(x, d) && 'opacity-40')}
            >
              <span className={cx('flex h-7 w-7 items-center justify-center rounded-full text-[13px] font-semibold', k === today && 'bg-[var(--accent)] text-[var(--on-accent)]')}>{format(x, 'd')}</span>
              <span className="mt-auto flex w-full flex-wrap gap-1 text-[10px]">
                {ev.slice(0, 2).map((e) => (
                  <span key={e.id} className="max-w-full truncate rounded px-1 text-white" style={{ background: e.color }}>
                    {e.title}
                  </span>
                ))}
                {open > 0 && <span className="rounded bg-[#ff9500]/20 px-1 text-[#c26a00]">{open} due</span>}
                {hl > 0 && <span className="rounded bg-[var(--success)]/20 px-1 text-[var(--success)]">{hl}✓</span>}
              </span>
            </button>
          )
        })}
      </div>
    </GlassPanel>
  )
}

/* ------------------------------- Dialogs ----------------------------- */

function EventDialog({ event, date, onClose }: { event: PlannerEvent | null; date: string; onClose: () => void }) {
  const base = fromDateKey(date)
  const defaultTarget = useCalendars((s) => s.target)
  const targets = writableTargets()
  const [target, setTarget] = useState(targets.some((t) => t.id === defaultTarget) ? defaultTarget : ORBIT)
  const ext = event?.ext
  const locked = !!ext && !ext.editable
  const [e, setE] = useState<PlannerEvent>(
    () =>
      event ?? {
        id: newId(),
        title: '',
        start: base.getTime() + 9 * 3_600_000,
        end: base.getTime() + 10 * 3_600_000,
        allDay: false,
        color: '#0a84ff',
        notes: '',
        createdAt: nowIso(),
        updatedAt: nowIso(),
      },
  )
  const toInput = (ms: number) => format(ms, "yyyy-MM-dd'T'HH:mm")
  return (
    <GlassDialog
      open
      onClose={onClose}
      title={locked ? 'Event' : event ? 'Edit event' : 'New event'}
      width={460}
      footer={
        <>
          {event && !locked && (
            <GlassButton
              variant="ghost"
              className="mr-auto text-[var(--danger)]"
              icon={<Trash2 size={16} />}
              onClick={async () => {
                if (await confirmDialog({ title: 'Delete this event?', body: ext ? `It will also be deleted from “${ext.calendarName}”.` : undefined, confirmLabel: 'Delete', danger: true })) {
                  try {
                    await deletePlannerEvent(e)
                    onClose()
                  } catch (err) {
                    toast(err instanceof Error ? err.message : 'Couldn’t delete the event.', 'error')
                  }
                }
              }}
            >
              Delete
            </GlassButton>
          )}
          <GlassButton onClick={onClose}>{locked ? 'Close' : 'Cancel'}</GlassButton>
          {!locked && (
            <GlassButton
              variant="primary"
              onClick={async () => {
                if (!e.title.trim()) return toast('Give the event a title.', 'error')
                if (e.end <= e.start) return toast('The event must end after it starts.', 'error')
                try {
                  await savePlannerEvent({ ...e, title: e.title.trim() }, event ? ORBIT : target)
                  onClose()
                } catch (err) {
                  toast(err instanceof Error ? err.message : 'Couldn’t save the event.', 'error')
                }
              }}
            >
              Save
            </GlassButton>
          )}
        </>
      }
    >
      <fieldset disabled={locked} className="flex flex-col gap-4">
        {ext && (
          <p className="rounded-[12px] bg-[var(--hover)] px-3 py-2 text-[13px] text-[var(--text-2)]" data-testid="event-calendar">
            From your calendar “{ext.calendarName}”.{' '}
            {locked ? (ext.recurring ? 'Repeating events are changed in your calendar app.' : 'This calendar is read-only.') : 'Changes are saved there too.'}
          </p>
        )}
        {!event && targets.length > 1 && (
          <Field label="Calendar">
            <select className="field" value={target} onChange={(x) => setTarget(x.target.value)} data-testid="event-target">
              {targets.map((t) => (
                <option key={t.id} value={t.id}>
                  {t.label}
                </option>
              ))}
            </select>
          </Field>
        )}
        <Field label="Title">
          <input className="field" value={e.title} onChange={(x) => setE({ ...e, title: x.target.value })} data-autofocus />
        </Field>
        <label className="flex items-center gap-2 text-[14px]">
          <input
            type="checkbox"
            className="h-5 w-5 accent-[var(--accent)]"
            checked={e.allDay}
            onChange={(x) => {
              const s = startOfDay(e.start).getTime()
              setE({ ...e, allDay: x.target.checked, start: x.target.checked ? s : s + 9 * 3_600_000, end: x.target.checked ? s + 86_400_000 : s + 10 * 3_600_000 })
            }}
          />
          All day
        </label>
        {e.allDay ? (
          <Field label="Date">
            <input
              type="date"
              className="field"
              value={toDateKey(e.start)}
              onChange={(x) => {
                if (!x.target.value) return
                const s = fromDateKey(x.target.value).getTime()
                setE({ ...e, start: s, end: s + 86_400_000 })
              }}
            />
          </Field>
        ) : (
          <div className="grid grid-cols-2 gap-3">
            <Field label="Starts">
              <input type="datetime-local" className="field" value={toInput(e.start)} onChange={(x) => x.target.value && setE({ ...e, start: new Date(x.target.value).getTime(), end: Math.max(e.end, new Date(x.target.value).getTime() + 15 * 60000) })} />
            </Field>
            <Field label="Ends">
              <input type="datetime-local" className="field" value={toInput(e.end)} onChange={(x) => x.target.value && setE({ ...e, end: new Date(x.target.value).getTime() })} />
            </Field>
          </div>
        )}
        {!ext && (event || target === ORBIT) && (
          <Field label="Colour">
            <div className="flex gap-2">
              {PROJECT_COLORS.map((c) => (
                <button key={c} aria-label={`Colour ${c}`} onClick={() => setE({ ...e, color: c })} className={cx('h-8 w-8 rounded-full', e.color === c && 'ring-2 ring-[var(--accent)] ring-offset-2')} style={{ background: c }} />
              ))}
            </div>
          </Field>
        )}
        <Field label="Notes">
          <textarea className="field" value={e.notes} onChange={(x) => setE({ ...e, notes: x.target.value })} />
        </Field>
      </fieldset>
    </GlassDialog>
  )
}

function HabitsDialog({ open, onClose }: { open: boolean; onClose: () => void }) {
  const habits = useLiveQuery(() => db.habits.toArray(), []) ?? []
  const [name, setName] = useState('')
  const add = async () => {
    const n = name.trim()
    if (!n) return
    setName('')
    const h: Habit = { id: newId(), name: n, color: PROJECT_COLORS[habits.length % PROJECT_COLORS.length], archived: false, createdAt: nowIso(), updatedAt: nowIso() }
    await db.habits.add(h)
  }
  return (
    <GlassDialog open={open} onClose={onClose} title="Habits" width={440}>
      <div className="flex flex-col gap-1">
        {habits.map((h) => (
          <div key={h.id} className="flex h-11 items-center gap-2">
            <span className="h-3 w-3 rounded-full" style={{ background: h.color }} />
            <input className="field h-9 min-h-9 flex-1 py-1" defaultValue={h.name} onBlur={(e) => void db.habits.update(h.id, { name: e.target.value.trim() || h.name, updatedAt: nowIso() })} />
            <GlassButton size="sm" variant="ghost" onClick={() => void db.habits.update(h.id, { archived: !h.archived, updatedAt: nowIso() })}>
              {h.archived ? 'Restore' : 'Archive'}
            </GlassButton>
            <GlassButton
              iconOnly
              size="sm"
              aria-label="Delete habit"
              icon={<Trash2 size={15} className="text-[var(--danger)]" />}
              onClick={async () => {
                if (await confirmDialog({ title: `Delete “${h.name}”?`, body: 'Its check-in history will be deleted too. Archive it instead to keep history.', confirmLabel: 'Delete', danger: true })) {
                  await db.transaction('rw', db.habits, db.habitLogs, async () => {
                    await db.habits.delete(h.id)
                    await db.habitLogs.where('habitId').equals(h.id).delete()
                  })
                }
              }}
            />
          </div>
        ))}
        <form
          className="mt-2 flex gap-2"
          onSubmit={(e) => {
            e.preventDefault()
            void add()
          }}
        >
          <input className="field flex-1" placeholder="e.g. Read 20 pages" value={name} onChange={(e) => setName(e.target.value)} data-autofocus />
          <GlassButton type="submit" variant="primary">
            Add
          </GlassButton>
        </form>
      </div>
    </GlassDialog>
  )
}
