/* One task, as on the iPad (ShellPages.swift taskRow): the circle, the name and what's known of it, then its exam,
 * project, priority and notebook. A tap (or hold) on it opens its menu. */
import { useLiveQuery } from 'dexie-react-hooks'
import { useNavigate } from 'react-router-dom'
import { BookText, Check, Flag } from 'lucide-react'
import type { Project, Task } from '../../db/types'
import { db } from '../../db/db'
import { setTaskDone } from '../../db/repo'
import { useHold } from '../../app/paper'
import { cx, toDateKey } from '../../lib/util'
import { daysUntil, isExam } from '../studyPlan/studyPlan'
import { friendlyDay } from './dates'
import { openTaskMenu } from './taskMenu'
import { weekdayNames } from './weekdays'

export function dueLabel(t: Task) {
  if (!t.dueDate) return null
  const base = friendlyDay(t.dueDate)
  return t.dueTime ? `${base} ${t.dueTime}` : base
}

/** "Overdue · Wed 30 Dec · 15:00 · 1 of 2 steps · Review 1 of 5 · Repeats Mon, Thu" */
export function taskMeta(task: Task, showDate = true): string {
  const done = task.status === 'done'
  const meta: string[] = []
  if (showDate && task.dueDate) {
    const day = friendlyDay(task.dueDate)
    meta.push(task.dueDate < toDateKey() && !done ? `Overdue · ${day}` : day)
  }
  if (task.dueTime) meta.push(task.dueTime)
  if (task.subtasks.length) meta.push(`${task.subtasks.filter((s) => s.done).length} of ${task.subtasks.length} steps`)
  if (task.reviewStep !== undefined) meta.push(`Review ${task.reviewStep + 1} of 5`)
  if (isExam(task) && task.dueDate) {
    const n = daysUntil(task.dueDate)
    meta.push(n > 1 ? `Exam in ${n} days` : n === 1 ? 'Exam tomorrow' : n === 0 ? 'Exam today' : 'Exam')
  }
  const r = task.recurrence
  if (r?.days?.length) meta.push(`Repeats ${weekdayNames(r.days)}`)
  else if (r) meta.push(`Repeats ${({ 'daily:1': 'daily', 'weekly:1': 'weekly', 'weekly:2': 'every 2 weeks', 'monthly:1': 'monthly' } as Record<string, string>)[`${r.freq}:${r.interval}`] ?? 'regularly'}`)
  return meta.join(' · ')
}

export function TaskCheck({ task }: { task: Task }) {
  const done = task.status === 'done'
  return (
    <button
      type="button"
      role="checkbox"
      aria-checked={done}
      aria-label={done ? `Mark “${task.title}” not done` : `Complete “${task.title}”`}
      onClick={(e) => {
        e.stopPropagation()
        void setTaskDone(task.id, !done)
      }}
      className={cx('pp-tick', done && 'pp-on')}
    >
      <span>{done && <Check size={14} strokeWidth={3} />}</span>
    </button>
  )
}

export function TaskRow({ task, project, compact, showDate = true }: { task: Task; project?: Project; compact?: boolean; showDate?: boolean }) {
  const nav = useNavigate()
  const done = task.status === 'done'
  const overdue = !done && !!task.dueDate && task.dueDate < toDateKey()
  const examId = task.description?.startsWith('exam:') ? task.description.slice(5) : ''
  const exam = useLiveQuery(() => (examId ? db.tasks.get(examId) : undefined), [examId])
  const meta = compact ? '' : taskMeta(task, showDate)
  const menu = (el: HTMLElement) => void openTaskMenu(el, task, nav)
  const hold = useHold((p) => menu(p.el))
  return (
    <div className="flex min-h-11 items-center gap-2" data-testid="task-row">
      <TaskCheck task={task} />
      <button type="button" className="min-w-0 flex-1 py-1.5 text-left select-none" aria-label={`Edit ${task.title}`} {...hold} onClick={(e) => menu(e.currentTarget)}>
        <span className={cx('line-clamp-2 block text-[15px] font-medium break-words', done && 'text-[var(--text-3)]')}>{task.title || 'Untitled task'}</span>
        {meta && <span className={cx('block text-[12px]', overdue ? 'text-[var(--danger)]' : 'text-[var(--text-2)]')}>{meta}</span>}
      </button>
      {exam && <span className="max-w-[30%] shrink-0 truncate rounded-full bg-[color-mix(in_srgb,var(--danger)_11%,transparent)] px-2 py-0.5 text-[11px] font-semibold text-[var(--danger)]">for {exam.title}</span>}
      {project && (
        <span className="max-w-[30%] shrink-0 truncate text-[12px] font-medium" style={{ color: project.color }}>
          ● {project.name}
        </span>
      )}
      {(task.priority === 'high' || task.priority === 'medium') && (
        <Flag size={15} className="shrink-0" color={task.priority === 'high' ? 'var(--danger)' : 'var(--warning)'} fill={task.priority === 'high' ? 'var(--danger)' : 'var(--warning)'} aria-label={`${task.priority} priority`} />
      )}
      {task.documentId && (
        <button
          type="button"
          className="flex h-11 w-9 shrink-0 items-center justify-center text-[var(--accent-text)]"
          aria-label="Open the notebook"
          onClick={() => nav(`/doc/${task.documentId}${task.pageId ? `?pageId=${task.pageId}` : ''}`)}
        >
          <BookText size={17} />
        </button>
      )}
    </div>
  )
}
