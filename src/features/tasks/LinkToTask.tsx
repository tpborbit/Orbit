import { useLiveQuery } from 'dexie-react-hooks'
import { db } from '../../db/db'
import { createTask } from '../../db/repo'
import type { Task } from '../../db/types'
import { PickerDialog } from '../../components/Picker'
import { toast } from '../../components/glass'
import { nowIso } from '../../lib/util'

export type TaskLink = NonNullable<Task['links']>[number]

/** All links of a task (the older single document/page link included). */
export function taskLinks(t: Task): TaskLink[] {
  const out: TaskLink[] = [...(t.links ?? [])]
  if (t.documentId && !out.some((l) => l.documentId === t.documentId && l.pageId === t.pageId)) out.unshift({ documentId: t.documentId, pageId: t.pageId })
  return out
}

/** Add links to a task (no duplicates). */
export async function addTaskLinks(taskId: string, add: TaskLink[]) {
  const t = await db.tasks.get(taskId)
  if (!t) return
  const links = [...(t.links ?? [])]
  for (const l of add) if (!links.some((x) => x.documentId === l.documentId && x.pageId === l.pageId)) links.push(l)
  await db.tasks.update(taskId, { links, updatedAt: nowIso() })
}

export async function removeTaskLink(t: Task, l: TaskLink) {
  const patch: Partial<Task> = { links: (t.links ?? []).filter((x) => !(x.documentId === l.documentId && x.pageId === l.pageId)), updatedAt: nowIso() }
  if (t.documentId === l.documentId && t.pageId === l.pageId) Object.assign(patch, { documentId: undefined, pageId: undefined })
  await db.tasks.update(t.id, patch)
}

/** Pick (or create) a task and attach the given documents / pages to it. */
export function LinkToTaskDialog({ open, links, onClose, onDone }: { open: boolean; links: TaskLink[]; onClose: () => void; onDone?: () => void }) {
  const tasks = useLiveQuery(() => db.tasks.filter((t) => t.status === 'todo' || t.status === 'in_progress').toArray(), []) ?? []
  const what = links.every((l) => l.pageId) ? `${links.length} page${links.length === 1 ? '' : 's'}` : `${links.length} document${links.length === 1 ? '' : 's'}`
  const finish = async (taskId: string, title: string) => {
    await addTaskLinks(taskId, links)
    toast(`Linked ${what} to “${title}”`, 'success')
    onClose()
    onDone?.()
  }
  return (
    <PickerDialog
      open={open}
      title={`Link ${what} to a task`}
      items={tasks.map((t) => ({ id: t.id, title: t.title, subtitle: t.dueDate ? `Due ${t.dueDate}` : undefined }))}
      onPick={(id) => void finish(id, tasks.find((t) => t.id === id)?.title ?? 'task')}
      onClose={onClose}
      createLabel="New task"
      onCreate={async (q) => {
        const t = await createTask({ title: q.trim() || 'Review linked pages' })
        await finish(t.id, t.title)
      }}
      emptyText="No open tasks — type a name to create one."
    />
  )
}
