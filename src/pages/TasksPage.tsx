import { useMemo, useState } from 'react'
import { useLiveQuery } from 'dexie-react-hooks'
import { useSearchParams } from 'react-router-dom'
import { ListChecks, Plus } from 'lucide-react'
import { db } from '../db/db'
import { createTask } from '../db/repo'
import type { TaskPriority } from '../db/types'
import { Page, PageHeader } from '../components/Page'
import { EmptyState, GlassButton, GlassPanel } from '../components/glass'
import { TaskRow } from '../features/tasks/TaskRow'
import { ExamsCard } from '../features/studyPlan/ExamsCard'
import { addExam } from '../features/studyPlan/studyPlan'
import { textDialog } from '../components/glass/confirm'
import { useTaskDialog } from '../features/tasks/TaskDialog'
import { filterTasks, sortTasks, type TaskView } from '../lib/metrics'
import { cx, toDateKey } from '../lib/util'

const VIEWS: Array<{ v: TaskView; label: string }> = [
  { v: 'inbox', label: 'Inbox' },
  { v: 'today', label: 'Today' },
  { v: 'upcoming', label: 'Upcoming' },
  { v: 'overdue', label: 'Overdue' },
  { v: 'all', label: 'All' },
  { v: 'completed', label: 'Completed' },
  { v: 'project', label: 'By project' },
]

export function TasksPage() {
  const [params, setParams] = useSearchParams()
  const view = (params.get('view') as TaskView) || 'today'
  const tasks = useLiveQuery(() => db.tasks.toArray(), []) ?? []
  const projects = useLiveQuery(() => db.projects.toArray(), []) ?? []
  const [q, setQ] = useState('')
  const [sort, setSort] = useState<'due' | 'priority' | 'created' | 'title'>('due')
  const [prio, setPrio] = useState<TaskPriority | ''>('')
  const [tag, setTag] = useState('')
  const [quick, setQuick] = useState('')
  const openNew = useTaskDialog((s) => s.openNew)
  const today = toDateKey()
  const projectMap = useMemo(() => new Map(projects.map((p) => [p.id, p])), [projects])
  const tags = useMemo(() => [...new Set(tasks.flatMap((t) => t.tags))].sort(), [tasks])

  const counts = useMemo(() => Object.fromEntries(VIEWS.map((v) => [v.v, v.v === 'project' || v.v === 'completed' || v.v === 'all' ? null : filterTasks(tasks, v.v, today).length])), [tasks, today])

  const refine = (list: typeof tasks) => {
    const s = q.trim().toLowerCase()
    return sortTasks(
      list.filter((t) => (!prio || t.priority === prio) && (!tag || t.tags.includes(tag)) && (!s || (t.title + ' ' + t.description + ' ' + t.tags.join(' ')).toLowerCase().includes(s))),
      view === 'completed' ? 'created' : sort,
    )
  }

  const quickAdd = async () => {
    const title = quick.trim()
    if (!title) return
    setQuick('')
    // Tasks added from Today are due today; from Inbox they stay unscheduled.
    await createTask({ title, dueDate: view === 'today' ? today : undefined })
  }

  const list = view === 'project' ? [] : refine(filterTasks(tasks, view, today))
  const completedSorted = view === 'completed' ? [...list].sort((a, b) => (b.completedAt ?? '').localeCompare(a.completedAt ?? '')) : list

  return (
    <Page>
      <PageHeader
        title="Tasks"
        actions={
          <>
            <GlassButton
              variant="glass"
              icon={<Plus size={18} />}
              data-testid="add-exam"
              onClick={async () => {
                const v = await textDialog({ title: 'New exam', body: 'Its name and date, like “Pharmacology 15 jan”, “สอบเภสัช 15 ม.ค.” or “Biochem quiz in 6 days”.', placeholder: 'Pharmacology 15 jan', confirmLabel: 'Add exam' })
                if (v?.trim()) await addExam(v.trim())
              }}
            >
              Exam
            </GlassButton>
            <GlassButton variant="primary" icon={<Plus size={18} />} onClick={() => openNew({ dueDate: view === 'today' ? today : undefined })}>
              New task
            </GlassButton>
          </>
        }
      />
      {/* the exams, counting down, with their study plans (moved here from Today) */}
      <ExamsCard tasks={tasks} compact />
      <div className="no-scrollbar mb-4 flex gap-1.5 overflow-x-auto pb-1" role="tablist">
        {VIEWS.map((v) => (
          <button
            key={v.v}
            role="tab"
            aria-selected={view === v.v}
            onClick={() => setParams({ view: v.v }, { replace: true })}
            className={cx(
              'glass-control flex h-9 shrink-0 items-center gap-1.5 rounded-full border px-3.5 text-[13px] font-medium',
              view === v.v ? 'border-transparent bg-[var(--accent)] text-[var(--on-accent)] hover:bg-[var(--accent)]' : 'hairline bg-[var(--glass-fill)]',
            )}
          >
            {v.label}
            {counts[v.v] ? <span className={cx('rounded-full px-1.5 text-[11px]', view === v.v ? 'bg-white/25' : v.v === 'overdue' ? 'bg-[var(--danger)] text-white' : 'bg-[var(--hover)]')}>{counts[v.v]}</span> : null}
          </button>
        ))}
      </div>

      <GlassPanel className="p-3 sm:p-4">
        <div className="mb-3 flex flex-wrap gap-2">
          <input className="field h-10 min-w-48 flex-1" placeholder="Search tasks" value={q} onChange={(e) => setQ(e.target.value)} aria-label="Search tasks" />
          <select className="field h-10" value={sort} onChange={(e) => setSort(e.target.value as typeof sort)} aria-label="Sort">
            <option value="due">Sort: due date</option>
            <option value="priority">Sort: priority</option>
            <option value="created">Sort: newest</option>
            <option value="title">Sort: title</option>
          </select>
          <select className="field h-10" value={prio} onChange={(e) => setPrio(e.target.value as TaskPriority | '')} aria-label="Priority filter">
            <option value="">Any priority</option>
            <option value="high">High</option>
            <option value="medium">Medium</option>
            <option value="low">Low</option>
            <option value="none">No priority</option>
          </select>
          {tags.length > 0 && (
            <select className="field h-10" value={tag} onChange={(e) => setTag(e.target.value)} aria-label="Tag filter">
              <option value="">Any tag</option>
              {tags.map((t) => (
                <option key={t} value={t}>
                  #{t}
                </option>
              ))}
            </select>
          )}
        </div>
        {(view === 'inbox' || view === 'today') && (
          <form
            className="mb-3 flex gap-2"
            onSubmit={(e) => {
              e.preventDefault()
              void quickAdd()
            }}
          >
            <input className="field h-11 flex-1" placeholder={view === 'today' ? 'Add a task for today' : 'Add to inbox'} value={quick} onChange={(e) => setQuick(e.target.value)} aria-label="Quick add task" />
            <GlassButton type="submit" variant="glass" icon={<Plus size={18} />}>
              Add
            </GlassButton>
          </form>
        )}

        {view === 'project' ? (
          <div className="flex flex-col gap-5">
            {[...projects, null].map((p) => {
              const items = refine(tasks.filter((t) => (p ? t.projectId === p.id : !t.projectId) && t.status !== 'cancelled' && t.status !== 'done'))
              if (!items.length) return null
              return (
                <div key={p?.id ?? 'none'}>
                  <div className="mb-1 flex items-center gap-2 px-1 text-[14px] font-semibold">
                    {p ? <span className="h-2.5 w-2.5 rounded-full" style={{ background: p.color }} /> : null}
                    {p ? `${p.icon} ${p.name}` : 'No project'}
                    <span className="text-[12px] font-normal text-[var(--text-2)]">{items.length}</span>
                  </div>
                  {items.map((t) => (
                    <TaskRow key={t.id} task={t} project={p ?? undefined} />
                  ))}
                </div>
              )
            })}
            {!tasks.some((t) => t.status !== 'done' && t.status !== 'cancelled') && <EmptyState icon={<ListChecks size={26} />} title="No open tasks" />}
          </div>
        ) : completedSorted.length ? (
          <div className="flex flex-col">
            {completedSorted.map((t) => (
              <TaskRow key={t.id} task={t} project={t.projectId ? projectMap.get(t.projectId) : undefined} />
            ))}
          </div>
        ) : (
          <EmptyState
            icon={<ListChecks size={26} />}
            title={
              view === 'today'
                ? 'Nothing due today'
                : view === 'overdue'
                  ? 'Nothing overdue'
                  : view === 'inbox'
                    ? 'Inbox zero'
                    : view === 'completed'
                      ? 'No completed tasks yet'
                      : 'No tasks'
            }
            body={view === 'inbox' ? 'Inbox holds tasks without a date or project.' : undefined}
          />
        )}
      </GlassPanel>
    </Page>
  )
}
