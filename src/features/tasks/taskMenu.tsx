/* What a tap on a task offers, in the iPad's words and order (ShellPages.swift taskMenu), and the two sheets it
 * opens: the checklist and the weekdays. */
import { useState } from 'react'
import { create } from 'zustand'
import { useLiveQuery } from 'dexie-react-hooks'
import { addDays, addMonths } from 'date-fns'
import { BookText, Calendar, CalendarPlus, Check, Clock, Flag, Folder, ListChecks, Pencil, Plus, Repeat, SlidersHorizontal, Timer, Trash2, X } from 'lucide-react'
import { db } from '../../db/db'
import { deleteTask, updateTask } from '../../db/repo'
import type { Task, TaskPriority } from '../../db/types'
import { askDate, askText, openMenu, PaperField, PaperGroup, PaperHint, PaperSheet, type MenuItem } from '../../app/paper'
import { useFocus } from '../../stores/focus'
import { newId, toDateKey } from '../../lib/util'
import { confirmDialog } from '../../components/glass'
import { useTaskDialog } from './TaskDialog'
import { weekdayNames, WEEK } from './weekdays'

const TIMES = ['08:00', '09:00', '12:00', '15:00', '18:00', '20:00']

export async function openTaskMenu(anchor: HTMLElement | { x: number; y: number }, task: Task, nav: (to: string) => void, first: MenuItem[] = []) {
  const projects = await db.projects.toArray()
  const set = (p: Partial<Task>) => void updateTask(task.id, p)
  const now = new Date()
  const today = toDateKey()
  const due = (label: string, key: string): MenuItem => ({ label, checked: (task.dueDate ?? '') === key, onClick: () => set({ dueDate: key || undefined }) })
  const saturday = toDateKey(addDays(now, (6 - now.getDay() + 7) % 7))
  const every = (label: string, freq: 'daily' | 'weekly' | 'monthly' | '', interval = 1): MenuItem => ({
    label,
    checked: !task.recurrence?.days?.length && (freq ? task.recurrence?.freq === freq && task.recurrence.interval === interval : !task.recurrence),
    onClick: () => set(freq ? { recurrence: { freq, interval }, dueDate: task.dueDate ?? today } : { recurrence: undefined }),
  })
  const days = task.recurrence?.days ?? []
  const steps = task.subtasks.length
  openMenu(
    anchor,
    [
      ...first,
      !!task.documentId && { label: 'Open the page', icon: <BookText size={18} />, onClick: () => nav(`/doc/${task.documentId}${task.pageId ? `?pageId=${task.pageId}` : ''}`) },
      {
        label: 'Focus on this',
        icon: <Timer size={18} />,
        onClick: () => {
          useFocus.getState().setLink({ taskId: task.id, projectId: task.projectId, subject: task.subject })
          useFocus.getState().start()
          nav('/focus')
        },
      },
      { label: 'Rename…', icon: <Pencil size={18} />, onClick: () => askText({ title: 'Rename task', value: task.title, done: (v) => set({ title: v }) }) },
      { label: steps ? `Checklist (${task.subtasks.filter((s) => s.done).length}/${steps})…` : 'Checklist…', icon: <ListChecks size={18} />, onClick: () => useTaskSheets.setState({ checklist: task.id }) },
      {
        label: 'Due',
        icon: <Calendar size={18} />,
        items: [
          due('Today', today),
          due('Tomorrow', toDateKey(addDays(now, 1))),
          due('Next week', toDateKey(addDays(now, 7))),
          due('No date', ''),
          { label: 'In 2 days', onClick: () => set({ dueDate: toDateKey(addDays(now, 2)) }) },
          { label: 'This weekend', onClick: () => set({ dueDate: saturday }) },
          { label: 'Next month', onClick: () => set({ dueDate: toDateKey(addMonths(now, 1)) }) },
          { label: 'Pick a date…', icon: <CalendarPlus size={18} />, onClick: () => askDate({ title: task.title, value: task.dueDate ?? today, done: (v) => set({ dueDate: v }) }) },
        ],
      },
      {
        label: 'Time',
        icon: <Clock size={18} />,
        items: [
          ...TIMES.map((t) => ({ label: t, checked: task.dueTime === t, onClick: () => set({ dueTime: t, dueDate: task.dueDate ?? today }) })),
          { label: 'No time', checked: !task.dueTime, onClick: () => set({ dueTime: undefined }) },
        ],
      },
      {
        label: 'Repeat',
        icon: <Repeat size={18} />,
        items: [
          every('Never', ''),
          every('Every day', 'daily'),
          every('Every week', 'weekly'),
          every('Every 2 weeks', 'weekly', 2),
          every('Every month', 'monthly'),
          { label: days.length ? `Weekdays: ${weekdayNames(days)}` : 'Weekdays…', checked: !!days.length, onClick: () => useTaskSheets.setState({ weekdays: task.id }) },
        ],
      },
      {
        label: 'Priority',
        icon: <Flag size={18} />,
        items: (
          [
            ['high', 'High'],
            ['medium', 'Medium'],
            ['low', 'Low'],
            ['none', 'None'],
          ] as Array<[TaskPriority, string]>
        ).map(([k, label]) => ({ label, checked: task.priority === k, onClick: () => set({ priority: k }) })),
      },
      {
        label: 'Project',
        icon: <Folder size={18} />,
        items: [
          { label: 'No project', checked: !task.projectId, onClick: () => set({ projectId: undefined }) },
          ...projects.filter((p) => p.status !== 'archived').map((p) => ({ label: p.name, checked: task.projectId === p.id, onClick: () => set({ projectId: p.id }) })),
        ],
      },
      { label: 'All details…', icon: <SlidersHorizontal size={18} />, onClick: () => useTaskDialog.getState().open(task.id) },
      {
        label: 'Delete',
        icon: <Trash2 size={18} />,
        danger: true,
        separator: true,
        onClick: () =>
          void confirmDialog({ title: 'Delete this task?', body: `“${task.title}” is removed for good.`, confirmLabel: 'Delete', danger: true }).then((yes) => (yes ? deleteTask(task.id) : undefined)),
      },
    ],
    task.title,
  )
}

export const useTaskSheets = create<{ checklist: string | null; weekdays: string | null }>(() => ({ checklist: null, weekdays: null }))

/** a task's checklist: tick, add, rename (tap), delete; saved as you go */
function Checklist({ id }: { id: string }) {
  const task = useLiveQuery(() => db.tasks.get(id), [id])
  const [step, setStep] = useState('')
  const close = () => useTaskSheets.setState({ checklist: null })
  if (!task) return null
  const save = (subtasks: Task['subtasks']) => void updateTask(id, { subtasks })
  const add = () => {
    if (!step.trim()) return
    save([...task.subtasks, { id: newId(), title: step.trim(), done: false }])
    setStep('')
  }
  return (
    <PaperSheet open onClose={close} title={task.title} width={460} confirm={{ label: 'Done', onClick: close }} testid="checklist">
      <PaperGroup>
        {!task.subtasks.length && <div className="pp-row pp-hint">No steps yet — tap + to add one</div>}
        {task.subtasks.map((s) => (
          <div key={s.id} className="pp-row">
            <button type="button" role="checkbox" aria-checked={s.done} aria-label={s.done ? 'Mark as not done' : 'Mark as done'} className={`pp-tick${s.done ? ' pp-on' : ''}`} onClick={() => save(task.subtasks.map((x) => (x.id === s.id ? { ...x, done: !x.done } : x)))}>
              <span>{s.done && <Check size={14} strokeWidth={3} />}</span>
            </button>
            <button type="button" className={`pp-row-label text-left${s.done ? ' text-[var(--text-2)]' : ''}`} onClick={() => askText({ title: 'Rename step', value: s.title, done: (v) => save(task.subtasks.map((x) => (x.id === s.id ? { ...x, title: v } : x))) })}>
              {s.title}
            </button>
            <button type="button" className="pp-btn pp-btn-quiet pp-btn-square" aria-label="Delete" onClick={() => save(task.subtasks.filter((x) => x.id !== s.id))}>
              <X size={17} />
            </button>
          </div>
        ))}
      </PaperGroup>
      <form
        className="flex gap-2"
        onSubmit={(e) => {
          e.preventDefault()
          add()
        }}
      >
        <PaperField value={step} onChange={(e) => setStep(e.target.value)} placeholder="Step" aria-label="Add to checklist" enterKeyHint="done" data-autofocus />
        <button type="submit" className="pp-btn pp-btn-primary pp-btn-square" aria-label="Add">
          <Plus size={18} />
        </button>
      </form>
      <PaperHint>Tap the circle to tick a step, tap its name to rename it, × deletes it.</PaperHint>
    </PaperSheet>
  )
}

/** the weekdays a task repeats on: tick them, then Save */
function Weekdays({ task }: { task: Task }) {
  const [days, setDays] = useState<number[]>(task.recurrence?.days ?? [])
  const close = () => useTaskSheets.setState({ weekdays: null })
  const save = () => {
    if (days.length) {
      // no date yet: the first chosen day from today
      let dueDate = task.dueDate
      for (let i = 0; i < 7 && !dueDate; i++) {
        const d = addDays(new Date(), i)
        if (days.includes(d.getDay())) dueDate = toDateKey(d)
      }
      void updateTask(task.id, { recurrence: { freq: 'weekly', interval: 1, days: [...days].sort() }, dueDate })
    } else if (task.recurrence?.days?.length) void updateTask(task.id, { recurrence: undefined })
    close()
  }
  return (
    <PaperSheet open onClose={close} title="Repeat on" width={400} confirm={{ label: 'Save', onClick: save }}>
      <PaperGroup note="When you tick the task, the next one is due on the next day chosen here.">
        {WEEK.map(([n, , name]) => (
          <button key={n} type="button" role="checkbox" aria-checked={days.includes(n)} className="pp-row" onClick={() => setDays(days.includes(n) ? days.filter((x) => x !== n) : [...days, n])}>
            <span className="pp-row-label">{name}</span>
            {days.includes(n) && <Check size={18} className="text-[var(--accent-text)]" />}
          </button>
        ))}
      </PaperGroup>
    </PaperSheet>
  )
}

export function TaskSheets() {
  const { checklist, weekdays } = useTaskSheets()
  const week = useLiveQuery(() => (weekdays ? db.tasks.get(weekdays) : undefined), [weekdays])
  return (
    <>
      {checklist && <Checklist id={checklist} />}
      {weekdays && week && week.id === weekdays && <Weekdays task={week} />}
    </>
  )
}
