import { useState } from 'react'
import { BookOpen, Check, Flag, Repeat, ListTree, CalendarClock } from 'lucide-react'
import { useNavigate } from 'react-router-dom'
import { format, isToday, isTomorrow } from 'date-fns'
import type { Project, Task } from '../../db/types'
import { setTaskDone } from '../../db/repo'
import { useTaskDialog } from './TaskDialog'
import { cx, fromDateKey, toDateKey } from '../../lib/util'

const PRIORITY = { high: '#ff3b30', medium: '#ff9500', low: '#0a84ff', none: '' } as const

export function dueLabel(t: Task) {
  if (!t.dueDate) return null
  const d = fromDateKey(t.dueDate)
  const base = isToday(d) ? 'Today' : isTomorrow(d) ? 'Tomorrow' : format(d, 'EEE d MMM')
  return t.dueTime ? `${base} ${t.dueTime}` : base
}

export function TaskCheck({ task, size = 22 }: { task: Task; size?: number }) {
  const done = task.status === 'done'
  const [pop, setPop] = useState(false)
  return (
    <button
      role="checkbox"
      aria-checked={done}
      aria-label={done ? `Mark “${task.title}” not done` : `Complete “${task.title}”`}
      onClick={(e) => {
        e.stopPropagation()
        setPop(true)
        void setTaskDone(task.id, !done)
      }}
      onAnimationEnd={() => setPop(false)}
      className={cx(
        'flex shrink-0 items-center justify-center rounded-full border-2 transition-colors',
        done ? 'border-[var(--success)] bg-[var(--success)] text-white' : 'border-[var(--text-3)] hover:border-[var(--accent)]',
        pop && 'anim-check',
      )}
      style={{ width: size, height: size, borderColor: !done && task.priority !== 'none' ? PRIORITY[task.priority] : undefined }}
    >
      {done && <Check size={size * 0.62} strokeWidth={3.2} />}
    </button>
  )
}

export function TaskRow({ task, project, compact }: { task: Task; project?: Project; compact?: boolean }) {
  const open = useTaskDialog((s) => s.open)
  const nav = useNavigate()
  const done = task.status === 'done'
  const overdue = !done && task.dueDate && task.dueDate < toDateKey()
  const due = dueLabel(task)
  const subDone = task.subtasks.filter((s) => s.done).length
  return (
    <div
      role="button"
      tabIndex={0}
      onClick={() => open(task.id)}
      onKeyDown={(e) => (e.key === 'Enter' || e.key === ' ') && (e.preventDefault(), open(task.id))}
      className={cx('glass-control flex w-full cursor-pointer items-start gap-3 rounded-[14px] px-3 text-left', compact ? 'py-2' : 'py-2.5')}
      data-testid="task-row"
    >
      <div className="pt-0.5">
        <TaskCheck task={task} />
      </div>
      <div className="min-w-0 flex-1">
        <div className={cx('text-[15px] leading-snug transition-opacity', done && 'text-[var(--text-3)] line-through')}>{task.title || 'Untitled task'}</div>
        {!compact && (due || project || task.subtasks.length || task.recurrence || task.tags.length || task.scheduledStart) && (
          <div className="mt-0.5 flex flex-wrap items-center gap-x-3 gap-y-0.5 text-[12px] text-[var(--text-2)]">
            {due && <span className={cx(overdue && 'font-semibold text-[var(--danger)]')}>{overdue ? `Overdue · ${due}` : due}</span>}
            {task.scheduledStart && (
              <span className="flex items-center gap-1">
                <CalendarClock size={12} />
                {format(task.scheduledStart, 'EEE HH:mm')}
              </span>
            )}
            {project && (
              <span className="flex items-center gap-1">
                <span className="h-2 w-2 rounded-full" style={{ background: project.color }} />
                {project.name}
              </span>
            )}
            {task.subtasks.length > 0 && (
              <span className="flex items-center gap-1">
                <ListTree size={12} />
                {subDone}/{task.subtasks.length}
              </span>
            )}
            {task.recurrence && <Repeat size={12} aria-label="Repeats" />}
            {task.reviewStep !== undefined && <span>📖 review {task.reviewStep + 1} of 5</span>}
            {task.tags.map((t) => (
              <span key={t}>#{t}</span>
            ))}
          </div>
        )}
      </div>
      {task.documentId && (
        <button
          className="-my-1 flex h-8 w-8 shrink-0 items-center justify-center rounded-full text-[var(--accent-text)] hover:bg-[var(--hover)]"
          aria-label="Open the notebook"
          onClick={(e) => {
            e.stopPropagation()
            nav(`/doc/${task.documentId}${task.pageId ? `?pageId=${task.pageId}` : ''}`)
          }}
        >
          <BookOpen size={16} />
        </button>
      )}
      {task.priority !== 'none' && <Flag size={14} className="mt-1 shrink-0" color={PRIORITY[task.priority]} fill={PRIORITY[task.priority]} aria-label={`${task.priority} priority`} />}
    </div>
  )
}
