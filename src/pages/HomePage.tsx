/* Today, as on the iPhone and iPad (Shell/ShellToday.swift): numbers at the top, the day as a timeline, the study
 * log, today's plan and focus, schedule and notebooks, the week, then flashcards. Customise shows, hides and
 * orders the cards. */
import { useEffect, useState } from 'react'
import { useNavigate } from 'react-router-dom'
import { useLiveQuery } from 'dexie-react-hooks'
import { addDays, format, startOfDay } from 'date-fns'
import { BookText, CalendarDays, FileText, GraduationCap, Pause, Play, RotateCcw, SlidersHorizontal, ArrowDown, ArrowUp, ArrowUpDown, SquarePen as Scribble } from 'lucide-react'
import { db } from '../db/db'
import { getDayNotebook } from '../features/nativeShell/nativeShell'
import { usePlannerEvents } from '../features/calendar/events'
import { openMenu, PaperAdd, PaperButton, PaperEmpty, PaperHeader, PaperHint, PaperPage, PaperSection, PaperStat, PaperStats } from '../app/paper'
import { addToToday } from '../app/paper/Frame'
import { TaskRow } from '../features/tasks/TaskRow'
import { useTasksView } from '../features/tasks/view'
import { focusByDay, studyStreak, weekStartKey } from '../features/tasks/dates'
import { daysUntil, isExam } from '../features/studyPlan/studyPlan'
import { FlashcardsCard } from '../features/cards/FlashcardsCard'
import { useCardsImport } from '../features/cards/CardsImportDialog'
import { StudyLog } from '../features/studyLog/StudyLogCard'
import { Bars, Ring, Timeline, type DayBlock } from '../features/today/views'
import { useFocus } from '../stores/focus'
import { remaining } from '../lib/timer'
import { cx, formatClock, fromDateKey, toDateKey } from '../lib/util'
import type { Task } from '../db/types'

const CARDS: Array<[string, string]> = [
  ['day', 'Your day'],
  ['log', 'Study log'],
  ['planfocus', 'Today’s plan & Focus'],
  ['schednb', 'Schedule & notebooks'],
  ['week', 'This week'],
  ['cards', 'Flashcards'],
]
const ORDER = 'orbit-today-order'
const HIDDEN = 'orbit-today-hidden'
const read = (key: string): string[] => {
  try {
    return JSON.parse(localStorage.getItem(key) ?? '[]') as string[]
  } catch {
    return []
  }
}
const minutes = (ms: number) => {
  const m = Math.floor(ms / 60000)
  return m >= 60 ? `${Math.floor(m / 60)}h ${m % 60}m` : `${m}m`
}

/** the order and the hidden cards, kept on this device */
function useCards() {
  const [state, set] = useState(() => ({ order: read(ORDER), hidden: read(HIDDEN) }))
  const order = [...state.order.filter((k) => CARDS.some((c) => c[0] === k)), ...CARDS.map((c) => c[0]).filter((k) => !state.order.includes(k))]
  const save = (next: { order: string[]; hidden: string[] }) => {
    localStorage.setItem(ORDER, JSON.stringify(next.order))
    localStorage.setItem(HIDDEN, JSON.stringify(next.hidden))
    set(next)
  }
  const customise = (el: HTMLElement) => {
    const name = (k: string) => CARDS.find((c) => c[0] === k)![1]
    const swap = (i: number, j: number) => {
      const o = [...order]
      ;[o[i], o[j]] = [o[j], o[i]]
      save({ order: o, hidden: state.hidden })
    }
    openMenu(
      el,
      [
        ...order.map((k) => ({ label: name(k), checked: !state.hidden.includes(k), onClick: () => save({ order, hidden: state.hidden.includes(k) ? state.hidden.filter((x) => x !== k) : [...state.hidden, k] }) })),
        {
          label: 'Order',
          icon: <ArrowUpDown size={18} />,
          separator: true,
          items: order.map((k, i) => ({
            label: `${i + 1}. ${name(k)}`,
            items: [
              { label: 'Move up', icon: <ArrowUp size={18} />, disabled: i === 0, onClick: () => swap(i, i - 1) },
              { label: 'Move down', icon: <ArrowDown size={18} />, disabled: i === order.length - 1, onClick: () => swap(i, i + 1) },
            ],
          })),
        },
        { label: 'Reset', icon: <RotateCcw size={18} />, onClick: () => save({ order: [], hidden: [] }) },
      ],
      'Customise Today',
    )
  }
  return { shown: order.filter((k) => !state.hidden.includes(k)), customise }
}

export function HomePage() {
  const nav = useNavigate()
  // the focus store's clock only moves while a timer runs; this one moves the day line and "tomorrow" along
  const ticked = useFocus((s) => s.now)
  const [minute, setMinute] = useState(() => Date.now())
  useEffect(() => {
    const t = setInterval(() => setMinute(Date.now()), 60_000)
    return () => clearInterval(t)
  }, [])
  const now = Math.max(ticked, minute)
  const timer = useFocus((s) => s.timer)
  const today = toDateKey()
  const tasks = useLiveQuery(() => db.tasks.toArray(), []) ?? []
  const projects = useLiveQuery(() => db.projects.toArray(), []) ?? []
  const sessions = useLiveQuery(() => db.focusSessions.toArray(), []) ?? []
  const focusMin = useLiveQuery(async () => (await db.settings.toCollection().first())?.focus.focusMin, []) ?? 25
  const docs = useLiveQuery(() => db.documents.orderBy('updatedAt').reverse().filter((d) => !d.isPlanner).limit(2).toArray(), []) ?? []
  const d0 = startOfDay(new Date())
  const events = [...usePlannerEvents(d0.getTime(), addDays(d0, 1).getTime())].sort((a, b) => a.start - b.start)
  const later = [...usePlannerEvents(addDays(d0, 1).getTime(), addDays(d0, 2).getTime())].sort((a, b) => a.start - b.start)
  const { shown, customise } = useCards()
  const projectMap = new Map(projects.map((p) => [p.id, p]))

  const by = focusByDay(sessions)
  const run = studyStreak(by)
  const doneToday = (t: Task) => t.status === 'done' && !!t.completedAt && toDateKey(new Date(t.completedAt)) === today
  const mine = tasks
    .filter((t) => t.status !== 'cancelled' && ((t.dueDate && (t.dueDate === today || (t.dueDate < today && t.status !== 'done'))) || doneToday(t)))
    .sort((a, b) => Number(a.status === 'done') - Number(b.status === 'done') || (a.dueTime ?? '').localeCompare(b.dueTime ?? ''))
  const doneCount = mine.filter((t) => t.status === 'done').length
  const open = tasks.filter((t) => t.status !== 'done' && t.status !== 'cancelled' && t.dueDate)
  const monday = weekStartKey()
  const nextMonday = toDateKey(addDays(fromDateKey(monday), 7))
  const dueWeek = open.filter((t) => t.dueDate! >= monday && t.dueDate! < nextMonday).length
  const overdue = open.filter((t) => t.dueDate! < today).length
  const goTasks = (filter: 'today' | 'overdue' | 'upcoming') => {
    useTasksView.setState({ filter, project: '' })
    nav('/tasks')
  }

  // the next exam, a pill by the title (the exams themselves are in Tasks)
  const exam = tasks.filter((t) => isExam(t) && t.status !== 'done' && t.status !== 'cancelled' && t.dueDate && t.dueDate >= today).sort((a, b) => a.dueDate!.localeCompare(b.dueDate!))[0]
  let pill = null
  if (exam) {
    const n = daysUntil(exam.dueDate!)
    const study = tasks.filter((t) => t.description === `exam:${exam.id}` && t.status !== 'cancelled')
    const said = `${exam.title} ${n === 0 ? 'today' : n === 1 ? 'tomorrow' : `in ${n} days`}${study.length ? ` · ${study.filter((t) => t.status === 'done').length} of ${study.length} studied` : ''}`
    pill = (
      <button
        type="button"
        data-testid="next-exam-pill"
        aria-label={said}
        onClick={() => {
          useTasksView.setState({ filter: 'today', project: '', exam: exam.id })
          nav('/tasks')
        }}
        className={cx('flex min-h-12 max-w-full items-center gap-1.5 rounded-full px-3 text-[13px] font-semibold', n <= 7 ? 'bg-[color-mix(in_srgb,var(--danger)_12%,transparent)] text-[var(--danger)]' : 'bg-[var(--accent-soft)] text-[var(--accent-text)]')}
      >
        <GraduationCap size={15} className="shrink-0" />
        <span className="truncate">{said}</span> ›
      </button>
    )
  }

  const blocks: DayBlock[] = [
    ...sessions.filter((s) => s.date === today && s.mode === 'focus').map((s) => ({ start: s.startedAt, end: s.endedAt, color: 'var(--accent)', dashed: false, title: tasks.find((t) => t.id === s.taskId)?.title ?? 'Focus' })),
    ...events.filter((e) => !e.allDay).map((e) => ({ start: e.start, end: e.end, color: e.color || 'var(--text-3)', dashed: true, title: e.title })),
    ...tasks
      .filter((t) => t.scheduledStart && t.status !== 'done' && toDateKey(new Date(t.scheduledStart)) === today)
      .map((t) => ({ start: t.scheduledStart!, end: t.scheduledStart! + Math.max(30, t.estimateMinutes ?? 0) * 60000, color: 'var(--accent-text)', dashed: true, title: t.title })),
  ]

  const eventRow = (e: (typeof events)[number]) => (
    <button key={e.id} type="button" className="flex min-h-12 w-full items-center gap-2.5 text-left" onClick={() => nav('/planner')}>
      <span className="h-[30px] w-1 shrink-0 rounded-full" style={{ background: e.color || 'var(--text-3)' }} />
      <span className="min-w-0 flex-1 truncate text-[14px] font-medium">{e.title}</span>
      <span className="text-[12px] text-[var(--text-2)]">{e.allDay ? 'All day' : format(e.start, 'HH:mm')}</span>
    </button>
  )
  const tomorrow = new Date(now).getHours() >= 20 ? (later.find((e) => !e.allDay) ?? later[0]) : undefined

  const status = timer.status
  const left = status === 'idle' ? focusMin * 60000 : remaining(timer, now)
  const todaySessions = sessions.filter((s) => s.date === today && s.mode === 'focus').length
  const weekDays = Array.from({ length: 7 }, (_, i) => addDays(fromDateKey(monday), i))
  const weekMs = weekDays.reduce((n, d) => n + (by.get(toDateKey(d)) ?? 0), 0)
  const doneWeek = tasks.filter((t) => t.status === 'done' && (t.completedAt ?? '') >= monday).length

  const openDay = async () => nav(`/doc/${(await getDayNotebook(toDateKey())).id}`)
  const nbRow = (key: string, icon: React.ReactNode, title: string, sub: string, onClick: () => void, side?: string) => (
    <button key={key} type="button" className="flex min-h-12 w-full items-center gap-3 text-left" onClick={onClick}>
      <span className="text-[var(--accent-text)]">{icon}</span>
      <span className="min-w-0 flex-1">
        <span className="block truncate text-[14px] font-semibold">{title}</span>
        <span className="block text-[12px] text-[var(--text-2)]">{sub}</span>
      </span>
      {side && <span className="text-[13px] font-semibold text-[var(--accent-text)]">{side}</span>}
    </button>
  )

  const cards: Record<string, React.ReactNode> = {
    day: (
      <PaperSection key="day" title="Your day" action={{ label: 'Open in Planner', onClick: () => nav('/planner') }}>
        <Timeline blocks={blocks} quiet="Focus sessions, events and planned tasks show here" now={now} />
        {!!blocks.length && <PaperHint>Solid: focus done · Dotted: planned and events · Tap a block to see what it is</PaperHint>}
      </PaperSection>
    ),
    log: <StudyLog key="log" />,
    planfocus: (
      <div key="planfocus" className="@container">
        <div className="grid gap-x-7 @[600px]:grid-cols-[minmax(0,1fr)_280px]">
          <PaperSection title="Today’s plan" action={{ label: 'All tasks', onClick: () => nav('/tasks') }}>
            {mine.length ? (
              mine.slice(0, 8).map((t) => <TaskRow key={t.id} task={t} project={projectMap.get(t.projectId ?? '')} showDate={t.dueDate !== today} />)
            ) : (
              <PaperEmpty body="Nothing due today. Add something below, or enjoy the free time." />
            )}
            {mine.length > 8 && <div className="text-[13px] text-[var(--text-2)]">+ {mine.length - 8} more in Tasks</div>}
            <PaperAdd placeholder="Add to today’s plan…" label="Add to today’s plan" testid="shell-today-add" onAdd={(v) => void addToToday(v)} />
          </PaperSection>
          <PaperSection title="Focus" action={{ label: 'Open', onClick: () => nav('/focus') }}>
            <div className="flex flex-col items-center gap-3">
              <Ring value={status === 'idle' ? 0 : 1 - left / Math.max(1, timer.plannedMs)} label={formatClock(left)} />
              <PaperButton
                variant="primary"
                className="w-full max-w-[320px] justify-center"
                icon={status === 'running' ? <Pause size={16} /> : <Play size={16} />}
                onClick={() => {
                  const f = useFocus.getState()
                  if (status === 'idle') f.start()
                  else if (status === 'running') f.pause()
                  else f.resume()
                }}
              >
                {status === 'idle' ? 'Start focus' : status === 'running' ? 'Pause' : 'Resume'}
              </PaperButton>
              <div className="text-[12px] text-[var(--text-2)]">
                {todaySessions} session{todaySessions === 1 ? '' : 's'} today
              </div>
            </div>
          </PaperSection>
        </div>
      </div>
    ),
    schednb: (
      <div key="schednb" className="@container">
        <div className="grid gap-x-7 @[560px]:grid-cols-2">
          <PaperSection title="Schedule" action={{ label: 'Planner', onClick: () => nav('/planner') }}>
            {events.slice(0, 6).map(eventRow)}
            {!events.length && <PaperEmpty icon={<CalendarDays size={22} />} body="No events today. Add one in the Planner." />}
            {tomorrow && (
              <>
                <div className="text-[11px] font-semibold text-[var(--text-2)]">TOMORROW</div>
                {eventRow(tomorrow)}
              </>
            )}
          </PaperSection>
          <PaperSection title="Today canvas & notebooks" action={{ label: 'Notebooks', onClick: () => nav('/documents') }}>
            {nbRow('canvas', <Scribble size={22} />, 'Today canvas', `Infinite notes · ${format(new Date(), 'EEE d MMM')}`, () => void openDay(), 'Open ›')}
            {docs.map((d) => nbRow(d.id, d.kind === 'pdf' ? <FileText size={22} /> : <BookText size={22} />, d.title, `Page ${Math.max(0, d.pages.findIndex((p) => p.id === d.lastPageId)) + 1} of ${d.pages.length}`, () => nav(`/doc/${d.id}`)))}
          </PaperSection>
        </div>
      </div>
    ),
    week: (
      <PaperSection key="week" title="This week" action={{ label: 'Insights', onClick: () => nav('/analytics') }}>
        <div className="mb-2 text-[14px] font-medium">
          {minutes(weekMs)} focused · {doneWeek} task{doneWeek === 1 ? '' : 's'} done · {run}-day streak
        </div>
        <Bars values={weekDays.map((d) => (by.get(toDateKey(d)) ?? 0) / 60000)} labels={weekDays.map((d) => format(d, 'EEEEE'))} highlight={weekDays.findIndex((d) => toDateKey(d) === today)} />
      </PaperSection>
    ),
    cards: (
      <PaperSection key="cards" title="Flashcards" action={{ label: 'Import', onClick: () => useCardsImport.getState().show() }}>
        <FlashcardsCard />
      </PaperSection>
    ),
  }

  return (
    <PaperPage>
      <PaperHeader
        title="Today"
        eyebrow={format(new Date(), 'EEEE d MMMM yyyy')}
        actions={
          <>
            {pill}
            <PaperButton icon={<SlidersHorizontal size={16} />} onClick={(e) => customise(e.currentTarget)}>
              Customise
            </PaperButton>
            <PaperButton icon={<CalendarDays size={16} />} onClick={() => nav('/planner')}>
              Plan
            </PaperButton>
          </>
        }
      />
      <PaperStats>
        <PaperStat label="Focused today" value={minutes(by.get(today) ?? 0)} onClick={() => nav('/analytics')} />
        <PaperStat label="Today’s plan" value={`${doneCount} / ${mine.length}`} note={mine.length ? `${Math.floor((doneCount / mine.length) * 100)}%` : undefined} onClick={() => goTasks('today')} />
        <PaperStat label="Study streak" value={`${run} day${run === 1 ? '' : 's'}`} onClick={() => nav('/analytics')} />
        <PaperStat label="Due this week" value={String(dueWeek)} note={overdue ? <span className="text-[var(--danger)]">{overdue} overdue</span> : undefined} onClick={() => goTasks(overdue ? 'overdue' : 'upcoming')} />
      </PaperStats>
      {shown.map((k) => cards[k])}
    </PaperPage>
  )
}
