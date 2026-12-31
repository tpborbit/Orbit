import { isAndroidApp } from '../native'
import { useMemo, useState } from 'react'
import { openWithZoom } from '../lib/motion'
import { useNavigate } from 'react-router-dom'
import { useLiveQuery } from 'dexie-react-hooks'
import { usePlannerEvents } from '../features/calendar/events'
import { format, startOfDay } from 'date-fns'
import { CalendarDays, FileUp, LayoutGrid, NotebookPen, Play, Plus, Sparkles, Timer } from 'lucide-react'
import { db } from '../db/db'
import { createBoard, createTask, getDayBoard } from '../db/repo'
import { Page, Section } from '../components/Page'
import { GlassButton, GlassPanel, ProgressBar } from '../components/glass'
import { TaskRow } from '../features/tasks/TaskRow'
import { filterTasks, sortTasks } from '../lib/metrics'
import { formatClock, formatMinutes, toDateKey, cx } from '../lib/util'
import { MODE_LABEL, useFocus } from '../stores/focus'
import { remaining } from '../lib/timer'
import { NextExamPill } from '../features/studyPlan/ExamsCard'
import { useCardsImport } from '../features/cards/CardsImportDialog'
import { FlashcardsCard } from '../features/cards/FlashcardsCard'
import { StudyLogCard } from '../features/studyLog/StudyLogCard'

function greeting(h: number) {
  return h < 5 ? 'Good night' : h < 12 ? 'Good morning' : h < 18 ? 'Good afternoon' : 'Good evening'
}

export function HomePage() {
  const nav = useNavigate()
  const today = toDateKey()
  const tasks = useLiveQuery(() => db.tasks.toArray(), []) ?? []
  const projects = useLiveQuery(() => db.projects.toArray(), []) ?? []
  const boards = useLiveQuery(() => db.boards.orderBy('updatedAt').reverse().limit(6).toArray(), []) ?? []
  const docs = useLiveQuery(() => db.documents.orderBy('updatedAt').reverse().limit(6).toArray(), []) ?? []
  const plan = useLiveQuery(() => db.dayPlans.get(today), [today])
  const sessions = useLiveQuery(() => db.focusSessions.where('date').equals(today).toArray(), [today]) ?? []
  const start = startOfDay(new Date()).getTime()
  const events = usePlannerEvents(start, start + 86_400_000)
  const habits = useLiveQuery(() => db.habits.filter((h) => !h.archived).toArray(), []) ?? []
  const logs = useLiveQuery(() => db.habitLogs.where('date').equals(today).toArray(), [today]) ?? []
  const timer = useFocus((s) => s.timer)
  const now = useFocus((s) => s.now)
  const [quick, setQuick] = useState('')
  const projectMap = useMemo(() => new Map(projects.map((p) => [p.id, p])), [projects])

  // the same order as Tasks → Today: overdue first, then by time, then priority
  const todayTasks = sortTasks(filterTasks(tasks, 'today', today), 'due')
  const doneToday = tasks.filter((t) => t.status === 'done' && t.completedAt && toDateKey(new Date(t.completedAt)) === today).length
  const priorities = (plan?.priorityTaskIds ?? []).map((id) => tasks.find((t) => t.id === id)).filter((t) => t && t.status !== 'done') as typeof tasks
  const focusMin = sessions.filter((s) => s.mode === 'focus').reduce((a, s) => a + s.elapsedMs, 0) / 60000
  const recent = [...boards.filter((b) => !b.plannerDate).map((b) => ({ kind: 'board' as const, id: b.id, title: b.name, at: b.updatedAt })), ...docs.map((d) => ({ kind: 'doc' as const, id: d.id, title: d.title, at: d.updatedAt }))]
    .sort((a, b) => b.at.localeCompare(a.at))
    .slice(0, 6)
  const habitsDone = logs.length

  return (
    <Page>
      <header className="mb-6 pr-0 sm:pr-40">
        <div className="text-[14px] font-medium text-[var(--text-2)]">{format(new Date(), 'EEEE, d MMMM')}</div>
        <div className="flex flex-wrap items-center justify-between gap-3">
          <h1 className="text-[32px] leading-tight font-bold tracking-tight sm:text-[38px]">{greeting(new Date().getHours())}.</h1>
          <NextExamPill tasks={tasks} onOpen={() => nav('/tasks')} />
        </div>
      </header>

      <div className="mb-6 grid grid-cols-2 gap-3 sm:grid-cols-4">
        {/* (the Android app, as the iPad: a dotted notebook for today) */}
        <QuickAction icon={<LayoutGrid size={20} />} label={isAndroidApp ? 'Today canvas' : 'Today’s canvas'} onClick={async () => nav(isAndroidApp ? `/doc/${(await (await import('../features/nativeShell/nativeShell')).getDayNotebook(today)).id}` : `/board/${(await getDayBoard(today)).id}`)} />
        <QuickAction icon={<Plus size={20} />} label="New board" onClick={async () => nav(`/board/${(await createBoard({ name: 'Untitled board' })).id}`)} />
        <QuickAction icon={<FileUp size={20} />} label="Import files" onClick={() => nav('/documents')} />
        <QuickAction icon={<Timer size={20} />} label={timer.status === 'idle' ? 'Start focus' : `${formatClock(remaining(timer, now))} ${MODE_LABEL[timer.mode]}`} onClick={() => nav('/focus')} accent={timer.status !== 'idle'} />
      </div>

      <div className="grid gap-5 lg:grid-cols-[1fr_340px]">
        <div>
          {priorities.length > 0 && (
            <Section title="Top priorities">
              <GlassPanel className="p-2">
                {priorities.map((t) => (
                  <TaskRow key={t.id} task={t} project={t.projectId ? projectMap.get(t.projectId) : undefined} />
                ))}
              </GlassPanel>
            </Section>
          )}
          <Section
            title="Today"
            action={
              <GlassButton size="sm" variant="ghost" onClick={() => nav('/tasks?view=today')}>
                All tasks
              </GlassButton>
            }
          >
            <GlassPanel className="p-2">
              <form
                className="flex gap-2 p-1"
                onSubmit={async (e) => {
                  e.preventDefault()
                  const title = quick.trim()
                  if (!title) return
                  setQuick('')
                  await createTask({ title, dueDate: today })
                }}
              >
                <input className="field h-10 flex-1" placeholder="Add a task for today" value={quick} onChange={(e) => setQuick(e.target.value)} aria-label="Add a task for today" />
                <GlassButton type="submit" variant="glass" iconOnly aria-label="Add" icon={<Plus size={18} />} />
              </form>
              {todayTasks.map((t) => (
                <TaskRow key={t.id} task={t} project={t.projectId ? projectMap.get(t.projectId) : undefined} />
              ))}
              {!todayTasks.length && (
                <div className="flex items-center gap-2 px-3 py-4 text-[14px] text-[var(--text-2)]">
                  <Sparkles size={16} /> {doneToday ? `All clear — ${doneToday} done today.` : 'Nothing due today.'}
                </div>
              )}
            </GlassPanel>
          </Section>

          <Section title="Study log">
            <StudyLogCard />
          </Section>

          {recent.length > 0 && (
            <Section title="Continue">
              <div className="grid grid-cols-1 gap-2 sm:grid-cols-2">
                {recent.map((r) => (
                  <button key={r.kind + r.id} onClick={(e) => (r.kind === 'board' ? nav(`/board/${r.id}`) : openWithZoom(e.currentTarget.querySelector<HTMLElement>('[data-doc-cover-of]'), () => nav(`/doc/${r.id}`)))} className="glass glass-control flex items-center gap-3 rounded-[16px] px-4 py-3 text-left">
                    <span data-doc-cover-of={r.kind === 'doc' ? r.id : undefined} className="flex h-9 w-9 items-center justify-center rounded-[10px] bg-[var(--accent-soft)] text-[var(--accent-text)]">{r.kind === 'board' ? <LayoutGrid size={18} /> : <NotebookPen size={18} />}</span>
                    <span className="min-w-0 flex-1 truncate text-[14px] font-medium">{r.title}</span>
                  </button>
                ))}
              </div>
            </Section>
          )}
        </div>

        <div>
          <Section title="Focus today">
            <GlassPanel className="flex items-center gap-4 p-4">
              <div className="flex-1">
                <div className="text-[28px] font-semibold tabular-nums">{formatMinutes(focusMin)}</div>
                <div className="text-[12px] text-[var(--text-2)]">{sessions.filter((s) => s.mode === 'focus' && s.status === 'completed').length} sessions completed</div>
              </div>
              <GlassButton
                variant="primary"
                icon={<Play size={17} />}
                onClick={() => {
                  if (timer.status === 'idle') useFocus.getState().start()
                  nav('/focus')
                }}
              >
                {timer.status === 'idle' ? 'Focus' : 'Open'}
              </GlassButton>
            </GlassPanel>
          </Section>

          <Section title="Schedule" action={<GlassButton size="sm" variant="ghost" icon={<CalendarDays size={14} />} onClick={() => nav('/planner')}>Planner</GlassButton>}>
            <GlassPanel className="p-3 text-[14px]">
              {!events.length && <div className="text-[var(--text-2)]">No events today.</div>}
              {events
                .sort((a, b) => a.start - b.start)
                .map((e) => (
                  <div key={e.id} className="flex items-center gap-2 py-1">
                    <span className="h-2.5 w-2.5 rounded-full" style={{ background: e.color }} />
                    <span className="w-12 tabular-nums text-[var(--text-2)]">{e.allDay ? 'All day' : format(e.start, 'HH:mm')}</span>
                    <span className="truncate">{e.title}</span>
                  </div>
                ))}
            </GlassPanel>
          </Section>

          {habits.length > 0 && (
            <Section title="Habits">
              <GlassPanel className="p-4">
                <div className="mb-2 flex justify-between text-[13px]">
                  <span>
                    {habitsDone} of {habits.length} today
                  </span>
                  <button className="text-[var(--accent-text)]" onClick={() => nav('/planner')}>
                    Check in
                  </button>
                </div>
                <ProgressBar value={habits.length ? habitsDone / habits.length : 0} color="var(--success)" />
              </GlassPanel>
            </Section>
          )}
        </div>
      </div>

      {/* flashcards last, under everything else (the owner's choice) */}
      <Section
        title="Flashcards"
        action={
          <GlassButton size="sm" variant="ghost" onClick={() => useCardsImport.getState().show()} data-testid="cards-import-open">
            Import
          </GlassButton>
        }
      >
        <FlashcardsCard />
      </Section>
    </Page>
  )
}

function QuickAction({ icon, label, onClick, accent }: { icon: React.ReactNode; label: string; onClick: () => void; accent?: boolean }) {
  return (
    <button onClick={onClick} className={cx('glass glass-control flex flex-col items-start gap-3 rounded-[20px] p-4 text-left', accent && 'ring-2 ring-[var(--accent)]')}>
      <span className="flex h-10 w-10 items-center justify-center rounded-[12px] bg-[var(--accent-soft)] text-[var(--accent-text)]">{icon}</span>
      <span className="text-[14px] font-semibold tabular-nums">{label}</span>
    </button>
  )
}
