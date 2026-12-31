/* Tasks, as on the iPhone and iPad (Shell/ShellTasks.swift): exams first, then Today / Upcoming / No date /
 * Overdue / All open / Done, add from the top, tap a task for its options. */
import { useEffect } from 'react'
import { useNavigate, useSearchParams } from 'react-router-dom'
import { useLiveQuery } from 'dexie-react-hooks'
import { addDays, format } from 'date-fns'
import { CalendarDays, Folder, Plus } from 'lucide-react'
import { db } from '../db/db'
import { createTask } from '../db/repo'
import type { Task } from '../db/types'
import { PaperAdd, PaperButton, PaperChip, PaperChips, PaperHeader, PaperHint, PaperPage, PaperSection } from '../app/paper'
import { TaskRow } from '../features/tasks/TaskRow'
import { parseTaskEntry } from '../features/tasks/quickEntry'
import { useTasksView, type TaskFilterKey } from '../features/tasks/view'
import { addExamAsk, ExamsSection } from '../features/studyPlan/ExamsCard'
import { fromDateKey, toDateKey } from '../lib/util'

const NOTHING: Record<TaskFilterKey, string> = {
  today: 'Nothing due today. Add a task above.',
  upcoming: 'Nothing coming up. Give a task a date and it shows here.',
  nodate: 'Every task has a date.',
  overdue: 'Nothing overdue. You’re on top of it.',
  done: 'Nothing finished yet. Tick a task’s circle and it moves here.',
  open: 'No open tasks. Add one above.',
}
const doneDay = (t: Task) => (t.completedAt ? toDateKey(new Date(t.completedAt)) : '')

export function TasksPage() {
  const nav = useNavigate()
  const [params, setParams] = useSearchParams()
  const tasks = useLiveQuery(() => db.tasks.toArray(), []) ?? []
  const projects = useLiveQuery(() => db.projects.toArray(), []) ?? []
  const { filter, project, exam } = useTasksView()
  const today = toDateKey()
  // links like /tasks?view=overdue (notifications, older bookmarks)
  useEffect(() => {
    const v = params.get('view')
    if (!v) return
    const map: Record<string, TaskFilterKey> = { today: 'today', upcoming: 'upcoming', overdue: 'overdue', all: 'open', completed: 'done', inbox: 'nodate' }
    useTasksView.setState({ filter: map[v] ?? 'today', project: '' })
    setParams({}, { replace: true })
  }, [params, setParams])

  const all = tasks.filter((t) => t.status !== 'cancelled')
  const open = all.filter((t) => t.status !== 'done')
  const byFilter: Record<TaskFilterKey, Task[]> = {
    today: open.filter((t) => t.dueDate && t.dueDate <= today),
    upcoming: open.filter((t) => (t.dueDate ?? '') > today),
    nodate: open.filter((t) => !t.dueDate),
    overdue: open.filter((t) => t.dueDate && t.dueDate < today),
    open,
    done: all.filter((t) => t.status === 'done'),
  }
  const list = byFilter[filter]
    .filter((t) => !project || t.projectId === project)
    .sort((a, b) => (filter === 'done' ? (b.completedAt ?? '').localeCompare(a.completedAt ?? '') : (a.dueDate || '9999').localeCompare(b.dueDate || '9999') || (a.dueTime ?? '').localeCompare(b.dueTime ?? '')))
  const projectMap = new Map(projects.map((p) => [p.id, p]))
  const name = projectMap.get(project)?.name

  const add = async (text: string) => {
    const q = parseTaskEntry(text)
    if (!q.title.trim()) return
    const fallback = filter === 'today' ? today : filter === 'upcoming' ? toDateKey(addDays(new Date(), 1)) : undefined
    await createTask({ title: q.title.trim(), dueDate: q.dueDate ?? fallback, ...(q.dueTime ? { dueTime: q.dueTime } : {}), ...(q.recurrence ? { recurrence: q.recurrence } : {}), ...(project ? { projectId: project } : {}) })
  }

  const chip = (k: TaskFilterKey, label: string) => (
    <PaperChip key={k} on={filter === k} count={byFilter[k].length} onClick={() => useTasksView.setState({ filter: k })}>
      {label}
    </PaperChip>
  )

  // Upcoming and Done are grouped by day
  let lastDay = ''
  return (
    <PaperPage>
      <PaperHeader
        title="Tasks"
        eyebrow={name ? `Project · ${name}` : open.length ? `${open.length} open` : 'Nothing open'}
        actions={
          <>
            <PaperButton icon={<Plus size={16} />} onClick={addExamAsk} data-testid="add-exam">
              Exam
            </PaperButton>
            <PaperButton icon={<Folder size={16} />} onClick={() => nav('/projects')}>
              Projects
            </PaperButton>
          </>
        }
      />
      {!project && <ExamsSection tasks={tasks} open={exam} onOpen={(id) => useTasksView.setState({ exam: id })} />}
      <PaperChips>
        {chip('today', 'Today')}
        {chip('upcoming', 'Upcoming')}
        {chip('nodate', 'No date')}
        {chip('overdue', 'Overdue')}
        {chip('open', 'All open')}
        {chip('done', 'Done')}
        {project && (
          <PaperChip on onClick={() => useTasksView.setState({ project: '' })}>
            ✕ {name ?? 'Project'}
          </PaperChip>
        )}
      </PaperChips>
      <PaperSection>
        <PaperAdd placeholder={filter === 'today' ? 'Add a task for today…' : 'Add a task…'} label="Add a task" testid="shell-task-add" onAdd={(v) => void add(v)} />
        {!list.length && (
          <div className="pp-empty">
            <p>{filter === 'today' && byFilter.upcoming.length ? 'Nothing due today.' : NOTHING[filter]}</p>
            {filter === 'today' && !!byFilter.upcoming.length && (
              <PaperButton icon={<CalendarDays size={16} />} onClick={() => useTasksView.setState({ filter: 'upcoming' })}>
                See upcoming
              </PaperButton>
            )}
          </div>
        )}
        {list.slice(0, 200).map((t) => {
          const day = filter === 'done' ? doneDay(t) : filter === 'upcoming' ? (t.dueDate ?? '') : ''
          const head = day && day !== lastDay
          if (day) lastDay = day
          return (
            <div key={t.id}>
              {head && <h3 className="mt-2 text-[13px] font-semibold text-[var(--text-2)]">{format(fromDateKey(day), 'EEEE d MMMM')}</h3>}
              <TaskRow task={t} project={projectMap.get(t.projectId ?? '')} showDate={filter !== 'upcoming'} />
            </div>
          )
        })}
      </PaperSection>
      <PaperHint>Tap a task to change its date, priority or project, rename it, focus on it or delete it.</PaperHint>
    </PaperPage>
  )
}
