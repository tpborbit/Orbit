import { addDays, addMonths, addWeeks, format } from 'date-fns'
import { db } from './db'
import type {
  CanvasObject,
  Board,
  OrbitDocument,
  Project,
  Settings,
  Task,
  VideoCategory,
  Workspace,
} from './types'
import { fromDateKey, newId, nowIso, toDateKey } from '../lib/util'
import { uniqueDocTitle } from './uniqueTitle'
import { copyItems } from './copyItems'
import { fileInUse } from './trash'

/* ------------------------------ Settings ------------------------------ */

export const DEFAULT_SETTINGS: Settings = {
  id: 'settings',
  theme: 'system',
  inputMode: 'pencil-write-finger-nav',
  pressure: true,
  defaultPaper: { color: 'white', pattern: 'dotted' },
  snapToGrid: false,
  reduceMotion: false,
  reduceTransparency: false,
  focus: {
    focusMin: 25,
    shortBreakMin: 5,
    longBreakMin: 15,
    sessionsBeforeLong: 4,
    autoStartNext: false,
    autoStartBreak: true,
    sound: true,
    notifications: false,
    preset: '25/5',
  },
  toolbar: ['select', 'hand', 'pen', 'pencil', 'highlighter', 'eraser', 'text', 'shape', 'underline', 'tape', 'image', 'sticker', 'laser', 'record', 'connector', 'ruler', 'insert'],
  accent: 'blue',
  seeded: false,
}

/** Fill in defaults and migrate older saved settings. */
export function normalizeSettings(s: Partial<Settings> | undefined): Settings {
  const merged: Settings = { ...DEFAULT_SETTINGS, ...s, focus: { ...DEFAULT_SETTINGS.focus, ...s?.focus } }
  // v0.2: individual pen buttons became one Pen button with a type picker
  const legacy = new Set(['fountain', 'ballpoint', 'brush'])
  const tb: Settings['toolbar'] = []
  for (const it of merged.toolbar as string[]) {
    // v0.3: lasso became a mode of the Select tool
    const v = (legacy.has(it) ? 'pen' : it === 'lasso' ? 'select' : it) as Settings['toolbar'][number]
    if (!tb.includes(v)) tb.push(v)
  }
  merged.toolbar = tb.length ? tb : DEFAULT_SETTINGS.toolbar
  // v0.5: tools added later (laser, record) show up once in an existing toolbar
  const ALL = DEFAULT_SETTINGS.toolbar
  const OLD = ['select', 'hand', 'pen', 'pencil', 'highlighter', 'eraser', 'text', 'shape', 'connector', 'insert']
  const seen = new Set<string>(merged.toolbarSeen ?? OLD)
  for (const it of ALL) {
    if (seen.has(it) || merged.toolbar.includes(it)) continue
    // (underline and tape beside Shapes, where the iPad puts them)
    const shape = it === 'underline' || it === 'tape' ? Math.max(merged.toolbar.indexOf('shape'), merged.toolbar.indexOf('underline')) : -1
    const at = shape >= 0 ? shape + 1 : merged.toolbar.indexOf('insert')
    merged.toolbar = at >= 0 ? [...merged.toolbar.slice(0, at), it, ...merged.toolbar.slice(at)] : [...merged.toolbar, it]
  }
  merged.toolbarSeen = [...ALL]
  return merged
}

export async function getSettings(): Promise<Settings> {
  return normalizeSettings(await db.settings.get('settings'))
}

export async function updateSettings(patch: Partial<Settings>) {
  // read and written as one step: quick changes one after the other never undo each other
  await updateSettingsWith(() => patch)
}

/** change settings based on their latest saved value (safe for quick repeated taps) */
export async function updateSettingsWith(fn: (cur: Settings) => Partial<Settings>) {
  await db.transaction('rw', db.settings, async () => {
    const cur = await getSettings()
    await db.settings.put({ ...cur, ...fn(cur), id: 'settings' })
  })
}

export const DEFAULT_VIDEO_CATEGORIES = [
  'Medical Student',
  'Deep Focus',
  'Rainy Day',
  'Lo-fi',
  'No Talking',
  'Study With Me + Pomodoro',
  'Night Study',
]

/** One-time first-run setup. Idempotent. */
export async function ensureSeeded() {
  await db.transaction('rw', db.settings, db.videoCategories, async () => {
    const s = await getSettings()
    if (s.seeded) return
    const now = nowIso()
    const cats: VideoCategory[] = DEFAULT_VIDEO_CATEGORIES.map((name) => ({
      id: 'cat-' + name.toLowerCase().replace(/[^a-z0-9]+/g, '-'),
      name,
      builtin: true,
      createdAt: now,
    }))
    await db.videoCategories.bulkPut(cats)
    // first time in Orbit: the Paper theme (the planner look), Classic paper.
    // A device that then signs in to an existing account takes that account's settings instead.
    const firstRun = (window as unknown as { __orbitFirstRunDefaults?: Partial<Settings> | null }).__orbitFirstRunDefaults ?? ({ cute: false, uiStyle: 'paper' } as Partial<Settings>)
    await db.settings.put({ ...s, ...firstRun, seeded: true })
  })
}

/* ------------------------------ Workspaces ---------------------------- */

export async function createWorkspace(name: string, color = '#0a84ff') {
  const now = nowIso()
  const w: Workspace = { id: newId(), name, color, createdAt: now, updatedAt: now }
  await db.workspaces.add(w)
  return w
}

/* -------------------------------- Boards ------------------------------ */

export async function createBoard(partial: Partial<Board> = {}) {
  const s = await getSettings()
  const now = nowIso()
  const b: Board = {
    id: newId(),
    name: 'Untitled board',
    background: s.defaultPaper,
    viewport: { x: 0, y: 0, scale: 1 },
    favorite: false,
    formatVersion: 1,
    createdAt: now,
    updatedAt: now,
    ...partial,
  }
  await db.boards.add(b)
  return b
}

export async function deleteBoard(id: string) {
  await db.transaction('rw', db.boards, db.canvasObjects, db.dayPlans, async () => {
    await db.canvasObjects.where('ownerId').equals(id).delete()
    await db.boards.delete(id)
    await db.dayPlans.toCollection().modify((p) => {
      if (p.boardId === id) delete p.boardId
    })
  })
}

/** Get or create the planner board for a given day. */
export async function getDayBoard(date: string) {
  const plan = await db.dayPlans.get(date)
  if (plan?.boardId) {
    const b = await db.boards.get(plan.boardId)
    if (b) return b
  }
  const board = await createBoard({
    name: `Plan · ${format(fromDateKey(date), 'EEE d MMM yyyy')}`,
    plannerDate: date,
  })
  // the rest of the day stays as it is now (its notebook, what was learned, notes typed meanwhile)
  await db.transaction('rw', db.dayPlans, async () => {
    const now = await db.dayPlans.get(date)
    await db.dayPlans.put({ priorityTaskIds: [], notes: '', ...now, date, boardId: board.id, updatedAt: nowIso() })
  })
  return board
}

/* ------------------------------ Documents ----------------------------- */

export async function deleteDocument(doc: OrbitDocument) {
  await db.transaction('rw', [db.documents, db.files, db.canvasObjects, db.thumbs, db.trash], async () => {
    for (const p of doc.pages) {
      await db.canvasObjects.where('ownerId').equals(`${doc.id}:${p.id}`).delete()
      await db.thumbs.delete(`${doc.id}:${p.id}`)
    }
    // The original file may be shared by duplicated documents — only delete if unused.
    // Pages pasted into other documents can also reference it.
    const fids = new Set<string>()
    if (doc.fileId) fids.add(doc.fileId)
    for (const p of doc.pages) if (p.source.kind === 'pdf' && p.source.fileId) fids.add(p.source.fileId)
    // (a document waiting in the Recycle Bin counts too: restoring it must find its PDF)
    for (const fid of fids) if (!(await fileInUse(fid, '', doc.id))) await db.files.delete(fid)
    // board objects referencing this document's pages are left in place but render a "missing" state
    await db.documents.delete(doc.id)
  })
}

export async function duplicateDocument(doc: OrbitDocument) {
  const now = nowIso()
  const pageMap = new Map<string, string>()
  const pages = doc.pages.map((p) => {
    const id = newId()
    pageMap.set(p.id, id)
    return { ...p, id }
  })
  const copy: OrbitDocument = {
    ...doc,
    id: newId(),
    title: `${doc.title} (copy)`,
    pages,
    favorite: false,
    lastPageId: undefined,
    createdAt: now,
    updatedAt: now,
  }
  await db.transaction('rw', db.documents, db.canvasObjects, db.recordings, async () => {
    copy.title = await uniqueDocTitle(copy.title, copy.folderId)
    await db.documents.add(copy)
    const objs: CanvasObject[] = []
    for (const p of doc.pages) objs.push(...(await db.canvasObjects.where('ownerId').equals(`${doc.id}:${p.id}`).toArray()))
    // new ids, with connectors, page links and groups following them
    if (objs.length) await db.canvasObjects.bulkAdd(copyItems(objs, { docId: doc.id }, { docId: copy.id, pageMap }))
    // the notebook's voice recordings come along (the audio itself is shared, never copied)
    const recs = await db.recordings.where('ownerKey').equals(doc.id).toArray()
    if (recs.length) await db.recordings.bulkAdd(recs.map((r) => ({ ...r, id: newId(), ownerKey: copy.id, createdAt: now, updatedAt: now })))
  })
  return copy
}

/* -------------------------------- Tasks ------------------------------- */

export function blankTask(partial: Partial<Task> = {}): Task {
  const now = nowIso()
  return {
    id: newId(),
    title: '',
    description: '',
    status: 'todo',
    priority: 'none',
    manualMinutes: 0,
    tags: [],
    subtasks: [],
    createdAt: now,
    updatedAt: now,
    ...partial,
  }
}

export async function createTask(partial: Partial<Task>) {
  const t = blankTask(partial)
  await db.tasks.add(t)
  return t
}

export async function updateTask(id: string, patch: Partial<Task>) {
  await db.tasks.update(id, { ...patch, updatedAt: nowIso() })
}

function nextDue(dateKey: string, r: NonNullable<Task['recurrence']>) {
  const d = fromDateKey(dateKey)
  const n = Math.max(1, r.interval)
  const days = r.freq === 'weekly' ? (r.days ?? []).filter((x) => Number.isInteger(x) && x >= 0 && x <= 6) : []
  if (days.length) {
    // weeks start on Monday: the next chosen day this week, else the first one n weeks on
    const pos = (d.getDay() + 6) % 7
    const wanted = days.map((x) => (x + 6) % 7).sort((a, b) => a - b)
    const later = wanted.find((x) => x > pos)
    return toDateKey(addDays(d, later !== undefined ? later - pos : n * 7 - pos + wanted[0]))
  }
  const next = r.freq === 'daily' ? addDays(d, n) : r.freq === 'weekly' ? addWeeks(d, n) : addMonths(d, n)
  return toDateKey(next)
}

/** spaced review of a page: the days after which each review comes (counted from the review before) */
export const REVIEW_DAYS = [1, 3, 7, 14, 30]

/**
 * Toggle completion. Completing a recurring task creates the next occurrence once
 * (guarded so re-completing never creates duplicates).
 */
export async function setTaskDone(id: string, done: boolean) {
  await db.transaction('rw', db.tasks, async () => {
    const t = await db.tasks.get(id)
    if (!t) return
    const now = nowIso()
    if (done) {
      await db.tasks.update(id, { status: 'done', completedAt: now, updatedAt: now })
      if (t.recurrence) {
        const exists = await db.tasks.filter((x) => x.recurringFromId === t.id).count()
        if (!exists) {
          const base = t.dueDate ?? toDateKey()
          await db.tasks.add(
            blankTask({
              title: t.title,
              description: t.description,
              priority: t.priority,
              dueDate: nextDue(base, t.recurrence),
              dueTime: t.dueTime,
              estimateMinutes: t.estimateMinutes,
              projectId: t.projectId,
              subject: t.subject,
              tags: [...t.tags],
              subtasks: t.subtasks.map((s) => ({ ...s, id: newId(), done: false })),
              recurrence: t.recurrence,
              recurringFromId: t.id,
            }),
          )
        }
      }
      // a page review done: the next one, a little further away (1 → 3 → 7 → 14 → 30 days)
      if (t.reviewStep !== undefined && t.reviewStep < REVIEW_DAYS.length - 1) {
        const exists = await db.tasks.filter((x) => x.recurringFromId === t.id).count()
        if (!exists) {
          const step = t.reviewStep + 1
          await db.tasks.add(
            blankTask({
              title: t.title,
              description: t.description,
              priority: t.priority,
              dueDate: toDateKey(addDays(new Date(), REVIEW_DAYS[step])),
              projectId: t.projectId,
              subject: t.subject,
              tags: [...t.tags],
              documentId: t.documentId,
              pageId: t.pageId,
              reviewStep: step,
              recurringFromId: t.id,
            }),
          )
        }
      }
    } else {
      await db.tasks.update(id, { status: 'todo', completedAt: undefined, updatedAt: now })
    }
  })
}

export async function deleteTask(id: string) {
  await db.transaction('rw', db.tasks, db.canvasObjects, db.dayPlans, async () => {
    await db.tasks.delete(id)
    await db.canvasObjects.where('type').equals('task').filter((o) => o.type === 'task' && o.data.refId === id).delete()
    await db.dayPlans.toCollection().modify((p) => {
      p.priorityTaskIds = p.priorityTaskIds.filter((x) => x !== id)
    })
  })
}

/* ------------------------------- Projects ----------------------------- */

export async function createProject(partial: Partial<Project>) {
  const now = nowIso()
  const p: Project = {
    id: newId(),
    name: 'New project',
    description: '',
    color: '#0a84ff',
    icon: '📁',
    status: 'active',
    notes: '',
    milestones: [],
    createdAt: now,
    updatedAt: now,
    ...partial,
  }
  await db.projects.add(p)
  return p
}

export async function deleteProject(id: string) {
  await db.transaction('rw', [db.projects, db.tasks, db.boards, db.documents, db.notes, db.goals], async () => {
    await db.projects.delete(id)
    // Detach — never delete user content just because a project is removed.
    await db.tasks.where('projectId').equals(id).modify((t) => void delete t.projectId)
    await db.boards.where('projectId').equals(id).modify((b) => void delete b.projectId)
    await db.documents.where('projectId').equals(id).modify((d) => void delete d.projectId)
    await db.notes.where('projectId').equals(id).modify((n) => void delete n.projectId)
    await db.goals.toCollection().modify((g) => {
      g.projectIds = g.projectIds.filter((x) => x !== id)
    })
  })
}
