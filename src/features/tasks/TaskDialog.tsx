import { useEffect, useState } from 'react'
import { create } from 'zustand'
import { useLiveQuery } from 'dexie-react-hooks'
import { useNavigate } from 'react-router-dom'
import { Plus, Timer, Trash2, X } from 'lucide-react'
import { db } from '../../db/db'
import { blankTask, deleteTask, setTaskDone } from '../../db/repo'
import type { Task, TaskPriority, TaskStatus } from '../../db/types'
import { GlassButton, GlassDialog, Field, confirmDialog, toast } from '../../components/glass'
import { actualMinutes } from '../../lib/metrics'
import { formatMinutes, newId, nowIso } from '../../lib/util'
import { useFocus } from '../../stores/focus'
import { format } from 'date-fns'
import { TaskSheets } from './taskMenu'

interface TaskDialogState {
  taskId: string | null
  draft: Partial<Task> | null
  onCreated?: (t: Task) => void
  open: (id: string) => void
  openNew: (draft?: Partial<Task>, onCreated?: (t: Task) => void) => void
  close: () => void
}

export const useTaskDialog = create<TaskDialogState>((set) => ({
  taskId: null,
  draft: null,
  open: (id) => set({ taskId: id, draft: null, onCreated: undefined }),
  openNew: (draft = {}, onCreated) => set({ taskId: null, draft, onCreated }),
  close: () => set({ taskId: null, draft: null, onCreated: undefined }),
}))

const toLocalInput = (ms?: number) => (ms ? format(ms, "yyyy-MM-dd'T'HH:mm") : '')

export function TaskDialogHost() {
  return (
    <>
      <Dialog />
      <TaskSheets />
    </>
  )
}

function Dialog() {
  const { taskId, draft, onCreated, close } = useTaskDialog()
  const existing = useLiveQuery(() => (taskId ? db.tasks.get(taskId) : undefined), [taskId])
  const projects = useLiveQuery(() => db.projects.toArray(), []) ?? []
  const documents = useLiveQuery(() => db.documents.toArray(), []) ?? []
  const sessions = useLiveQuery(() => (taskId ? db.focusSessions.where('taskId').equals(taskId).toArray() : []), [taskId]) ?? []
  const [t, setT] = useState<Task | null>(null)
  const [newSub, setNewSub] = useState('')
  const nav = useNavigate()
  const open = !!taskId || !!draft

  useEffect(() => {
    if (draft) setT(blankTask(draft))
  }, [draft])
  useEffect(() => {
    if (existing) setT((cur) => (cur?.id === existing.id ? cur : existing))
  }, [existing])
  useEffect(() => {
    if (!open) setT(null)
  }, [open])

  if (!open || !t) return null
  const isNew = !taskId
  const patch = (p: Partial<Task>) => setT({ ...t, ...p })

  const save = async () => {
    if (!t.title.trim()) {
      toast('Give the task a title first.', 'error')
      return
    }
    const rec = { ...t, title: t.title.trim(), updatedAt: nowIso() }
    try {
      if (isNew) {
        await db.tasks.add(rec)
        onCreated?.(rec)
      } else {
        const wasDone = existing?.status === 'done'
        const nowDone = rec.status === 'done'
        // Completion goes through setTaskDone so recurrence and completedAt stay consistent.
        await db.tasks.put({
          ...rec,
          status: nowDone && !wasDone ? existing?.status ?? 'todo' : rec.status,
          completedAt: nowDone ? rec.completedAt : undefined,
        })
        if (nowDone && !wasDone) await setTaskDone(rec.id, true)
      }
      close()
    } catch (e) {
      toast(`Could not save task: ${(e as Error).message}`, 'error')
    }
  }

  const remove = async () => {
    if (!(await confirmDialog({ title: 'Delete this task?', body: 'It will also be removed from any boards it is placed on.', confirmLabel: 'Delete', danger: true }))) return
    await deleteTask(t.id)
    close()
    toast('Task deleted')
  }

  const doc = documents.find((d) => d.id === t.documentId)
  const actual = actualMinutes(t, sessions)

  return (
    <GlassDialog
      open
      onClose={close}
      title={isNew ? 'New task' : 'Task'}
      width={560}
      footer={
        <>
          {!isNew && (
            <GlassButton variant="ghost" icon={<Trash2 size={17} />} className="mr-auto text-[var(--danger)]" onClick={remove}>
              Delete
            </GlassButton>
          )}
          {!isNew && (
            <GlassButton
              variant="glass"
              icon={<Timer size={17} />}
              onClick={async () => {
                await save()
                useFocus.getState().setLink({ taskId: t.id, projectId: t.projectId, subject: t.subject })
                nav('/focus')
              }}
            >
              Focus
            </GlassButton>
          )}
          <GlassButton onClick={close}>Cancel</GlassButton>
          <GlassButton variant="primary" onClick={save}>
            {isNew ? 'Add task' : 'Save'}
          </GlassButton>
        </>
      }
    >
      <div className="flex flex-col gap-4">
        <input
          className="field text-[18px] font-semibold"
          placeholder="Task title"
          value={t.title}
          onChange={(e) => patch({ title: e.target.value })}
          onKeyDown={(e) => e.key === 'Enter' && save()}
          data-autofocus
          aria-label="Task title"
        />
        <textarea className="field min-h-20" placeholder="Description" value={t.description} onChange={(e) => patch({ description: e.target.value })} aria-label="Description" />
        <div className="grid grid-cols-2 gap-3">
          <Field label="Status">
            <select className="field" value={t.status} onChange={(e) => patch({ status: e.target.value as TaskStatus })}>
              <option value="todo">To do</option>
              <option value="in_progress">In progress</option>
              <option value="done">Done</option>
              <option value="cancelled">Cancelled</option>
            </select>
          </Field>
          <Field label="Priority">
            <select className="field" value={t.priority} onChange={(e) => patch({ priority: e.target.value as TaskPriority })}>
              <option value="none">None</option>
              <option value="low">Low</option>
              <option value="medium">Medium</option>
              <option value="high">High</option>
            </select>
          </Field>
          <Field label="Due date">
            <input type="date" className="field" value={t.dueDate ?? ''} onChange={(e) => patch({ dueDate: e.target.value || undefined })} />
          </Field>
          <Field label="Due time">
            <input type="time" className="field" value={t.dueTime ?? ''} onChange={(e) => patch({ dueTime: e.target.value || undefined })} disabled={!t.dueDate} />
          </Field>
          <Field label="Scheduled block" hint="When you plan to work on it">
            <input
              type="datetime-local"
              className="field"
              value={toLocalInput(t.scheduledStart)}
              onChange={(e) => patch({ scheduledStart: e.target.value ? new Date(e.target.value).getTime() : undefined })}
            />
          </Field>
          <Field label="Estimate (minutes)">
            <input type="number" min={0} className="field" value={t.estimateMinutes ?? ''} onChange={(e) => patch({ estimateMinutes: e.target.value ? Math.max(0, Number(e.target.value)) : undefined })} />
          </Field>
          <Field label="Project">
            <select className="field" value={t.projectId ?? ''} onChange={(e) => patch({ projectId: e.target.value || undefined })}>
              <option value="">No project</option>
              {projects.map((p) => (
                <option key={p.id} value={p.id}>
                  {p.icon} {p.name}
                </option>
              ))}
            </select>
          </Field>
          <Field label="Subject / category">
            <input className="field" value={t.subject ?? ''} onChange={(e) => patch({ subject: e.target.value || undefined })} placeholder="e.g. Math" />
          </Field>
          <Field label="Repeat">
            <select
              className="field"
              value={t.recurrence?.freq ?? ''}
              onChange={(e) => patch({ recurrence: e.target.value ? { freq: e.target.value as 'daily', interval: t.recurrence?.interval ?? 1 } : undefined })}
            >
              <option value="">Does not repeat</option>
              <option value="daily">Daily</option>
              <option value="weekly">Weekly</option>
              <option value="monthly">Monthly</option>
            </select>
          </Field>
          <Field label="Every">
            <input
              type="number"
              min={1}
              className="field"
              disabled={!t.recurrence}
              value={t.recurrence?.interval ?? 1}
              onChange={(e) => t.recurrence && patch({ recurrence: { ...t.recurrence, interval: Math.max(1, Number(e.target.value) || 1) } })}
            />
          </Field>
        </div>
        <Field label="Tags" hint="Separate with commas">
          <input
            className="field"
            value={t.tags.join(', ')}
            onChange={(e) =>
              patch({
                tags: e.target.value
                  .split(',')
                  .map((x) => x.trim())
                  .filter(Boolean),
              })
            }
          />
        </Field>
        <div>
          <div className="mb-1.5 text-[13px] font-medium text-[var(--text-2)]">Subtasks</div>
          <ul className="flex flex-col gap-1">
            {t.subtasks.map((s) => (
              <li key={s.id} className="flex items-center gap-2">
                <input
                  type="checkbox"
                  className="h-5 w-5 accent-[var(--accent)]"
                  checked={s.done}
                  onChange={(e) => patch({ subtasks: t.subtasks.map((x) => (x.id === s.id ? { ...x, done: e.target.checked } : x)) })}
                  aria-label={`Subtask ${s.title}`}
                />
                <input className="field h-9 min-h-9 flex-1 py-1" value={s.title} onChange={(e) => patch({ subtasks: t.subtasks.map((x) => (x.id === s.id ? { ...x, title: e.target.value } : x)) })} />
                <GlassButton iconOnly size="sm" aria-label="Remove subtask" icon={<X size={16} />} onClick={() => patch({ subtasks: t.subtasks.filter((x) => x.id !== s.id) })} />
              </li>
            ))}
          </ul>
          <div className="mt-1 flex gap-2">
            <input
              className="field h-9 min-h-9 flex-1 py-1"
              placeholder="Add subtask"
              value={newSub}
              onChange={(e) => setNewSub(e.target.value)}
              onKeyDown={(e) => {
                if (e.key === 'Enter' && newSub.trim()) {
                  e.preventDefault()
                  patch({ subtasks: [...t.subtasks, { id: newId(), title: newSub.trim(), done: false }] })
                  setNewSub('')
                }
              }}
            />
            <GlassButton
              iconOnly
              size="sm"
              aria-label="Add subtask"
              icon={<Plus size={16} />}
              onClick={() => {
                if (!newSub.trim()) return
                patch({ subtasks: [...t.subtasks, { id: newId(), title: newSub.trim(), done: false }] })
                setNewSub('')
              }}
            />
          </div>
        </div>
        <div className="grid grid-cols-2 gap-3">
          <Field label="Linked planner / document">
            <select className="field" value={t.documentId ?? ''} onChange={(e) => patch({ documentId: e.target.value || undefined, pageId: undefined })}>
              <option value="">None</option>
              {documents.map((d) => (
                <option key={d.id} value={d.id}>
                  {d.title}
                </option>
              ))}
            </select>
          </Field>
          <Field label="Page">
            <select className="field" value={t.pageId ?? ''} disabled={!doc} onChange={(e) => patch({ pageId: e.target.value || undefined })}>
              <option value="">First page</option>
              {doc?.pages.map((p, i) => (
                <option key={p.id} value={p.id}>
                  Page {i + 1}
                </option>
              ))}
            </select>
          </Field>
        </div>
        {doc && (
          <GlassButton variant="glass" size="sm" onClick={() => (close(), nav(`/doc/${doc.id}${t.pageId ? `?page=${t.pageId}` : ''}`))}>
            Open linked page
          </GlassButton>
        )}
        {(t.links ?? []).length > 0 && (
          <div data-testid="task-links">
            <div className="mb-1 text-[13px] font-semibold text-[var(--text-2)]">Linked pages & documents</div>
            <div className="flex flex-col gap-1">
              {(t.links ?? []).map((l) => {
                const d = documents.find((x) => x.id === l.documentId)
                const pi = d && l.pageId ? d.pages.findIndex((p) => p.id === l.pageId) : -1
                return (
                  <div key={l.documentId + (l.pageId ?? '')} className="flex items-center gap-2 rounded-[10px] bg-[var(--hover)] px-2 py-1.5 text-[13px]">
                    <span className="min-w-0 flex-1 truncate">
                      {d ? d.title : 'Removed document'}
                      {l.pageId && (pi >= 0 ? ` · page ${pi + 1}` : ' · removed page')}
                    </span>
                    {d && (
                      <GlassButton size="sm" variant="glass" onClick={() => (close(), nav(`/doc/${d.id}${l.pageId ? `?page=${l.pageId}` : ''}`))}>
                        Open
                      </GlassButton>
                    )}
                    <GlassButton size="sm" variant="ghost" aria-label="Remove link" onClick={() => patch({ links: (t.links ?? []).filter((x) => x !== l) })}>
                      ✕
                    </GlassButton>
                  </div>
                )
              })}
            </div>
          </div>
        )}
        <div className="grid grid-cols-2 gap-3">
          <Field label="Manually logged (minutes)" hint="Added to focus-session time">
            <input type="number" min={0} className="field" value={t.manualMinutes} onChange={(e) => patch({ manualMinutes: Math.max(0, Number(e.target.value) || 0) })} />
          </Field>
          <div className="flex flex-col justify-center rounded-[12px] bg-[var(--hover)] px-3 text-[13px]">
            <span className="text-[var(--text-2)]">Actual time spent</span>
            <span className="text-[17px] font-semibold">{formatMinutes(actual)}</span>
            {t.estimateMinutes ? <span className="text-[12px] text-[var(--text-3)]">Estimate {formatMinutes(t.estimateMinutes)}</span> : null}
          </div>
        </div>
      </div>
    </GlassDialog>
  )
}
