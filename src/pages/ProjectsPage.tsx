import { useMemo, useState } from 'react'
import { useNavigate, useParams, useSearchParams } from 'react-router-dom'
import { useLiveQuery } from 'dexie-react-hooks'
import { format } from 'date-fns'
import { FolderKanban, LayoutGrid, Minus, Plus, Target, Trash2, X, FileText, NotebookText } from 'lucide-react'
import { db } from '../db/db'
import { createBoard, createProject, createTask, deleteProject } from '../db/repo'
import type { Goal, Project, ProjectStatus, Task } from '../db/types'
import { askDate, askText, openMenu, PaperAdd, PaperBack, PaperButton, PaperChip, PaperChips, PaperEmpty, PaperGroup, PaperHeader, PaperHint, PaperPage, PaperRow, PaperSegmented, PaperStat, PaperStats, PaperTick, useHold } from '../app/paper'
import { Badge, Field, GlassButton, GlassDialog, GlassPanel, GlassSegmentedControl, ProgressBar, EmptyState, confirmDialog, toast } from '../components/glass'
import { TaskRow } from '../features/tasks/TaskRow'
import { goalProgress } from '../lib/metrics'
import { friendlyDay } from '../features/tasks/dates'
import { useTasksView, type TaskFilterKey } from '../features/tasks/view'
import { isAndroidApp } from '../native'
import { PROJECT_COLORS, cx, fromDateKey, newId, nowIso, toDateKey } from '../lib/util'
import { PickerDialog } from '../components/Picker'
import { makeObject } from '../canvas/store'
import { DEFAULT_SIZES } from '../canvas/nodes'

const STATUS_LABEL: Record<ProjectStatus, string> = { planning: 'Planning', active: 'Active', on_hold: 'On hold', completed: 'Completed', archived: 'Archived' }
const ICONS = ['📁', '📚', '🧪', '📐', '🎯', '💡', '🚀', '🎨', '📝', '🏆', '🧠', '💼']

const COLUMNS: Array<[ProjectStatus, string]> = [
  ['planning', 'Planned'],
  ['active', 'Active'],
  ['on_hold', 'Paused'],
  ['completed', 'Completed'],
]

/** ask for a name, then make the project (same colour as the iPad's) */
function newProject() {
  askText({ title: 'New project', placeholder: 'Project name', button: 'Create', done: (name) => name.trim() && void createProject({ name: name.trim(), color: '#0a84ff' }) })
}

export function ProjectsPage() {
  const [params, setParams] = useSearchParams()
  const nav = useNavigate()
  const projects = useLiveQuery(() => db.projects.toArray(), []) ?? []
  const tasks = useLiveQuery(() => db.tasks.toArray(), []) ?? []
  const goals = useLiveQuery(() => db.goals.toArray(), []) ?? []
  const [goalEdit, setGoalEdit] = useState<Goal | 'new' | null>(null)
  const tab = params.get('tab') === 'goals' ? 'goals' : 'projects'
  // goals are the website's; the app shows them only to someone who has some
  const hasGoals = !isAndroidApp || goals.length > 0 || tab === 'goals'

  const today = toDateKey()
  const active = projects.filter((p) => p.status === 'active')
  const openTasks = tasks.filter((t) => t.status === 'in_progress' || (t.status === 'todo' && !!t.projectId)).length
  const overdue = tasks.filter((t) => !!t.dueDate && t.dueDate < today && t.status !== 'done').length
  const doneMonth = tasks.filter((t) => t.status === 'done' && (t.completedAt ?? '').startsWith(today.slice(0, 7))).length
  const archived = projects.filter((p) => p.status === 'archived')

  const showTasks = (filter: TaskFilterKey) => {
    useTasksView.setState({ filter, project: '' })
    nav('/tasks')
  }

  return (
    <PaperPage max={1300}>
      <PaperHeader
        title={tab === 'goals' ? 'Goals' : 'Projects'}
        eyebrow={tab === 'goals' ? 'What you are working towards' : active.length ? `${active.length} active` : 'None active'}
        actions={
          <>
            {hasGoals && (
              <PaperSegmented
                label="Show"
                value={tab}
                onChange={(t) => setParams(t === 'goals' ? { tab: 'goals' } : {}, { replace: true })}
                options={[
                  { value: 'projects', label: 'Projects' },
                  { value: 'goals', label: 'Goals' },
                ]}
              />
            )}
            <PaperButton variant="primary" icon={<Plus size={17} />} onClick={() => (tab === 'goals' ? setGoalEdit('new') : newProject())}>
              {tab === 'goals' ? 'New goal' : 'New project'}
            </PaperButton>
          </>
        }
      />
      {tab === 'goals' ? (
        <GoalsView onEdit={setGoalEdit} />
      ) : !projects.length ? (
        <PaperEmpty
          icon={<FolderKanban size={28} />}
          title="No projects yet"
          body="A project keeps the tasks, notes and milestones of one course or piece of work together."
          action={
            <PaperButton variant="primary" icon={<Plus size={17} />} onClick={() => newProject()}>
              New project
            </PaperButton>
          }
        />
      ) : (
        <>
          <PaperStats>
            <PaperStat
              label="Active projects"
              value={active.length}
              onClick={() => {
                if (!active.length) return void toast('No active projects', 'info')
                openMenu(
                  document.activeElement as HTMLElement,
                  active.map((p) => ({ label: p.name, onClick: () => nav(`/projects/${p.id}`) })),
                  'Active projects',
                )
              }}
            />
            <PaperStat label="Open tasks" value={openTasks} onClick={() => showTasks('open')} />
            <PaperStat label="Overdue" value={overdue} note={overdue ? <span className="text-[var(--danger)]">needs a look</span> : undefined} onClick={() => showTasks('overdue')} />
            <PaperStat label="Done this month" value={doneMonth} onClick={() => showTasks('done')} />
          </PaperStats>
          <PaperHint>Tap a project for its notes, milestones and tasks. Hold one to rename it, move it to another column or delete it.</PaperHint>
          <div className="@container">
            <div className="grid grid-cols-1 items-start gap-3 @[400px]:grid-cols-2 @[640px]:grid-cols-4">
              {COLUMNS.map(([status, name]) => {
                const mine = projects.filter((p) => p.status === status)
                return (
                  <section key={status} className="flex min-w-0 flex-col gap-2.5" aria-label={name} data-testid={`column-${status}`}>
                    <h2 className="flex items-baseline gap-2 text-[15px] font-bold">
                      {name}
                      <span className="text-[12px] font-semibold text-[var(--text-2)]">{mine.length}</span>
                    </h2>
                    {mine.map((p) => (
                      <ProjectCard key={p.id} project={p} tasks={tasks.filter((t) => t.projectId === p.id)} />
                    ))}
                    {!mine.length && <p className="pp-hint">Nothing here</p>}
                  </section>
                )
              })}
            </div>
          </div>
          {archived.length > 0 && (
            <PaperChips label="Archived projects">
              <span className="self-center text-[13px] text-[var(--text-2)]">Archived projects:</span>
              {archived.map((p) => (
                <PaperChip key={p.id} onClick={() => nav(`/projects/${p.id}`)}>
                  {p.name}
                </PaperChip>
              ))}
            </PaperChips>
          )}
        </>
      )}
      {goalEdit && <GoalDialog goal={goalEdit === 'new' ? null : goalEdit} onClose={() => setGoalEdit(null)} />}
    </PaperPage>
  )
}

async function removeProject(p: Project) {
  if (!(await confirmDialog({ title: `Delete “${p.name}”?`, body: 'Tasks, boards, documents and notes are kept and simply unlinked.', confirmLabel: 'Delete project', danger: true }))) return false
  await deleteProject(p.id)
  return true
}

function ProjectCard({ project: p, tasks }: { project: Project; tasks: Task[] }) {
  const nav = useNavigate()
  const done = tasks.filter((t) => t.status === 'done').length
  const patch = (x: Partial<Project>) => void db.projects.update(p.id, { ...x, updatedAt: nowIso() })
  const hold = useHold(({ el }) =>
    openMenu(
      el,
      [
        { label: 'Move to', items: [...COLUMNS, ['archived', 'Archived'] as [ProjectStatus, string]].map(([k, label]) => ({ label, checked: p.status === k, onClick: () => patch({ status: k }) })) },
        {
          label: 'Rename…',
          onClick: () => askText({ title: 'Rename project', value: p.name, button: 'Save', done: (v) => v.trim() && patch({ name: v.trim() }) }),
        },
        {
          label: 'Add a task…',
          onClick: () => askText({ title: `New task in ${p.name}`, placeholder: 'Task', button: 'Add', done: (v) => v.trim() && void createTask({ title: v.trim(), projectId: p.id }) }),
        },
        { label: 'Details, notes & milestones', onClick: () => nav(`/projects/${p.id}`) },
        { label: 'Delete project', danger: true, onClick: () => void removeProject(p) },
      ],
      p.name,
    ),
  )
  const late = !!p.targetDate && p.targetDate < toDateKey() && p.status !== 'completed'
  return (
    <button type="button" className="pp-card pp-card-tap flex select-none flex-col gap-1.5 !p-3 text-left [-webkit-touch-callout:none]" {...hold} onClick={() => nav(`/projects/${p.id}`)} data-testid="project-card">
      <span className="flex items-start gap-1.5 text-[15px] font-semibold">
        <span aria-hidden style={{ color: p.color }}>
          ●
        </span>
        <span className="line-clamp-2 min-w-0 break-words">{p.name}</span>
      </span>
      {p.description && <span className="line-clamp-2 text-[12px] text-[var(--text-2)]">{p.description}</span>}
      <span className="flex justify-between text-[12px]">
        <span className="text-[var(--text-2)]">Tasks</span>
        <span className="font-semibold">
          {done}/{tasks.length}
        </span>
      </span>
      <span className="block h-[5px] overflow-hidden rounded-full bg-[var(--hover)]">
        <span className="block h-full rounded-full" style={{ width: `${tasks.length ? (done / tasks.length) * 100 : 0}%`, background: p.color }} />
      </span>
      {p.targetDate && <span className={cx('text-[12px]', late ? 'text-[var(--danger)]' : 'text-[var(--text-2)]')}>Ends {friendlyDay(p.targetDate)}</span>}
    </button>
  )
}

function GoalsView({ onEdit }: { onEdit: (g: Goal) => void }) {
  const goals = useLiveQuery(() => db.goals.toArray(), []) ?? []
  const tasks = useLiveQuery(() => db.tasks.toArray(), []) ?? []
  const projects = useLiveQuery(() => db.projects.toArray(), []) ?? []
  if (!goals.length)
    return (
      <GlassPanel>
        <EmptyState icon={<Target size={26} />} title="No goals yet" body="Goals measure progress either from linked projects' tasks, or from a number you update (e.g. practice tests taken)." />
      </GlassPanel>
    )
  return (
    <div className="grid grid-cols-[repeat(auto-fill,minmax(300px,1fr))] gap-4">
      {goals
        .filter((g) => !g.archived)
        .map((g) => {
          const v = goalProgress(g, tasks)
          return (
            <GlassPanel key={g.id} className="p-4">
              <button className="block w-full text-left" onClick={() => onEdit(g)}>
                <div className="mb-1 text-[16px] font-semibold">{g.title}</div>
                {g.description && <div className="mb-2 line-clamp-2 text-[13px] text-[var(--text-2)]">{g.description}</div>}
                <ProgressBar value={v} color="#bf5af2" />
                <div className="mt-1.5 text-[12px] text-[var(--text-2)]">
                  {g.measure.kind === 'numeric'
                    ? `${g.measure.current} / ${g.measure.target} ${g.measure.unit}`
                    : v === null
                      ? 'No measurable progress yet — link projects that have tasks'
                      : `${Math.round(v * 100)}% · average of ${g.projectIds.length} project${g.projectIds.length === 1 ? '' : 's'}`}
                  {g.targetDate && ` · by ${format(fromDateKey(g.targetDate), 'd MMM yyyy')}`}
                </div>
              </button>
              {g.measure.kind === 'numeric' && (
                <div className="mt-3 flex items-center gap-2">
                  <GlassButton
                    variant="glass"
                    iconOnly
                    size="sm"
                    aria-label="Decrease"
                    icon={<Minus size={16} />}
                    onClick={() => g.measure.kind === 'numeric' && void db.goals.update(g.id, { measure: { ...g.measure, current: Math.max(0, g.measure.current - 1) }, updatedAt: nowIso() })}
                  />
                  <GlassButton
                    variant="glass"
                    iconOnly
                    size="sm"
                    aria-label="Increase"
                    icon={<Plus size={16} />}
                    onClick={() => g.measure.kind === 'numeric' && void db.goals.update(g.id, { measure: { ...g.measure, current: g.measure.current + 1 }, updatedAt: nowIso() })}
                  />
                </div>
              )}
              {g.measure.kind === 'projects' && g.projectIds.length > 0 && (
                <div className="mt-2 flex flex-wrap gap-1">
                  {g.projectIds.map((id) => {
                    const p = projects.find((x) => x.id === id)
                    return p ? <Badge key={id} color={p.color}>{p.name}</Badge> : null
                  })}
                </div>
              )}
            </GlassPanel>
          )
        })}
    </div>
  )
}

function GoalDialog({ goal, onClose }: { goal: Goal | null; onClose: () => void }) {
  const projects = useLiveQuery(() => db.projects.toArray(), []) ?? []
  const [g, setG] = useState<Goal>(
    () =>
      goal ?? {
        id: newId(),
        title: '',
        description: '',
        projectIds: [],
        measure: { kind: 'projects' },
        archived: false,
        createdAt: nowIso(),
        updatedAt: nowIso(),
      },
  )
  const save = async () => {
    if (!g.title.trim()) return toast('Give the goal a title.', 'error')
    await db.goals.put({ ...g, title: g.title.trim(), updatedAt: nowIso() })
    onClose()
  }
  return (
    <GlassDialog
      open
      onClose={onClose}
      title={goal ? 'Edit goal' : 'New goal'}
      width={520}
      footer={
        <>
          {goal && (
            <GlassButton
              variant="ghost"
              className="mr-auto text-[var(--danger)]"
              icon={<Trash2 size={16} />}
              onClick={async () => {
                if (await confirmDialog({ title: 'Delete this goal?', confirmLabel: 'Delete', danger: true })) {
                  await db.goals.delete(g.id)
                  onClose()
                }
              }}
            >
              Delete
            </GlassButton>
          )}
          <GlassButton onClick={onClose}>Cancel</GlassButton>
          <GlassButton variant="primary" onClick={save}>
            Save
          </GlassButton>
        </>
      }
    >
      <div className="flex flex-col gap-4">
        <Field label="Goal">
          <input className="field" value={g.title} onChange={(e) => setG({ ...g, title: e.target.value })} placeholder="e.g. Score 1500+ on the SAT" data-autofocus />
        </Field>
        <Field label="Description">
          <textarea className="field" value={g.description} onChange={(e) => setG({ ...g, description: e.target.value })} />
        </Field>
        <Field label="Target date">
          <input type="date" className="field" value={g.targetDate ?? ''} onChange={(e) => setG({ ...g, targetDate: e.target.value || undefined })} />
        </Field>
        <Field label="Measure progress by">
          <GlassSegmentedControl
            value={g.measure.kind}
            onChange={(k) => setG({ ...g, measure: k === 'projects' ? { kind: 'projects' } : { kind: 'numeric', unit: 'times', target: 10, current: 0 } })}
            options={[
              { value: 'projects', label: 'Linked projects' },
              { value: 'numeric', label: 'A number' },
            ]}
          />
        </Field>
        {g.measure.kind === 'numeric' ? (
          <div className="grid grid-cols-3 gap-3">
            <Field label="Current">
              <input type="number" min={0} className="field" value={g.measure.current} onChange={(e) => g.measure.kind === 'numeric' && setG({ ...g, measure: { ...g.measure, current: Math.max(0, Number(e.target.value)) } })} />
            </Field>
            <Field label="Target">
              <input type="number" min={1} className="field" value={g.measure.target} onChange={(e) => g.measure.kind === 'numeric' && setG({ ...g, measure: { ...g.measure, target: Math.max(1, Number(e.target.value)) } })} />
            </Field>
            <Field label="Unit">
              <input className="field" value={g.measure.unit} onChange={(e) => g.measure.kind === 'numeric' && setG({ ...g, measure: { ...g.measure, unit: e.target.value } })} />
            </Field>
          </div>
        ) : (
          <div>
            <div className="mb-1 text-[12px] text-[var(--text-2)]">Progress = average task completion of these projects (projects with no tasks are ignored).</div>
            <div className="flex flex-wrap gap-2">
              {projects.map((p) => {
                const on = g.projectIds.includes(p.id)
                return (
                  <button
                    key={p.id}
                    onClick={() => setG({ ...g, projectIds: on ? g.projectIds.filter((x) => x !== p.id) : [...g.projectIds, p.id] })}
                    aria-pressed={on}
                    className={cx('h-9 rounded-full border px-3 text-[13px]', on ? 'border-transparent bg-[var(--accent)] text-[var(--on-accent)]' : 'hairline')}
                  >
                    {p.icon} {p.name}
                  </button>
                )
              })}
              {!projects.length && <span className="text-[13px] text-[var(--text-2)]">Create a project first.</span>}
            </div>
          </div>
        )}
      </div>
    </GlassDialog>
  )
}

/* ------------------------------ Detail ------------------------------ */

export function ProjectDetailPage() {
  const { id = '' } = useParams()
  const project = useLiveQuery(() => db.projects.get(id), [id])
  const nav = useNavigate()
  if (project === undefined) return <div className="flex h-full items-center justify-center text-[var(--text-2)]">Loading…</div>
  if (!project)
    return (
      <PaperPage>
        <PaperEmpty icon={<FolderKanban size={26} />} title="Project not found" action={<PaperButton onClick={() => nav('/projects')}>Back</PaperButton>} />
      </PaperPage>
    )
  return <ProjectDetail key={project.id} project={project} />
}

function ProjectDetail({ project }: { project: Project }) {
  const nav = useNavigate()
  const tasks = useLiveQuery(() => db.tasks.where('projectId').equals(project.id).toArray(), [project.id]) ?? []
  const boards = useLiveQuery(() => db.boards.where('projectId').equals(project.id).toArray(), [project.id]) ?? []
  const docs = useLiveQuery(() => db.documents.where('projectId').equals(project.id).toArray(), [project.id]) ?? []
  const notes = useLiveQuery(() => db.notes.where('projectId').equals(project.id).toArray(), [project.id]) ?? []
  const allBoards = useLiveQuery(() => db.boards.toArray(), []) ?? []
  const [placeOpen, setPlaceOpen] = useState(false)
  const upd = (p: Partial<Project>) => void db.projects.update(project.id, { ...p, updatedAt: nowIso() })
  const mine = useMemo(
    () => tasks.filter((t) => t.status !== 'cancelled').sort((a, b) => Number(a.status === 'done') - Number(b.status === 'done') || (a.dueDate ?? '9').localeCompare(b.dueDate ?? '9')),
    [tasks],
  )
  const done = mine.filter((t) => t.status === 'done').length
  const setMilestones = (milestones: Project['milestones']) => upd({ milestones })
  const date = (key: 'startDate' | 'targetDate', title: string) => askDate({ title, value: project[key] ?? '', button: 'Save', allowNone: true, done: (v) => upd({ [key]: v || undefined }) })

  return (
    <PaperPage max={760}>
      <PaperHeader
        back={<PaperBack label="Projects" onClick={() => nav('/projects')} />}
        eyebrow={mine.length ? `${done} of ${mine.length} tasks (${Math.round((done / mine.length) * 100)}%)` : 'Add tasks to track progress'}
        title={
          <span className="flex min-w-0" data-testid="project-title">
            <input
              key={project.name}
              className="min-w-0 flex-1 bg-transparent outline-none [font:inherit]"
              defaultValue={project.name}
              onBlur={(e) => upd({ name: e.target.value.trim() || 'Untitled project' })}
              aria-label="Project name"
            />
          </span>
        }
      />
      <PaperGroup title="About">
        <PaperRow
          label={<span className={cx('whitespace-pre-wrap', !project.description && 'text-[var(--text-2)]')}>{project.description || 'Add a description…'}</span>}
          onClick={() => askText({ allowEmpty: true, title: 'Description', value: project.description ?? '', button: 'Save', done: (v) => upd({ description: v }) })}
        />
        <PaperRow
          label="Dates"
          value={project.startDate || project.targetDate ? `${project.startDate ? friendlyDay(project.startDate) : '…'} → ${project.targetDate ? friendlyDay(project.targetDate) : '…'}` : 'Not set'}
          onClick={(el) =>
            openMenu(el, [
              { label: 'End date…', onClick: () => date('targetDate', 'End date') },
              { label: 'Start date…', onClick: () => date('startDate', 'Start date') },
            ])
          }
        />
        <PaperRow
          label="Status"
          value={STATUS_LABEL[project.status]}
          onClick={(el) => openMenu(el, (Object.entries(STATUS_LABEL) as Array<[ProjectStatus, string]>).map(([k, label]) => ({ label, checked: project.status === k, onClick: () => upd({ status: k }) })))}
        />
        <PaperRow label="Icon" value={project.icon} onClick={(el) => openMenu(el, ICONS.map((icon) => ({ label: icon, checked: project.icon === icon, onClick: () => upd({ icon }) })))} />
        <PaperRow label={<span className="whitespace-nowrap">Colour</span>}>
          <span className="flex flex-wrap justify-end gap-2">
            {PROJECT_COLORS.map((c) => (
              <button key={c} type="button" aria-label={`Colour ${c}`} aria-pressed={project.color === c} onClick={() => upd({ color: c })} className={cx('h-7 w-7 rounded-full', project.color === c && 'ring-2 ring-[var(--accent)] ring-offset-2')} style={{ background: c }} />
            ))}
          </span>
        </PaperRow>
      </PaperGroup>

      <PaperGroup title="Notes">
        <textarea
          className="min-h-36 w-full resize-y bg-transparent p-3 text-[16px] outline-none"
          defaultValue={project.notes}
          onBlur={(e) => upd({ notes: e.target.value })}
          aria-label="Project notes"
        />
      </PaperGroup>

      <PaperGroup title="Milestones">
        {project.milestones.map((m) => (
          <div key={m.id} className="flex min-h-12 items-center gap-1 pr-1">
            <PaperTick done={m.done} label={m.title} onClick={() => setMilestones(project.milestones.map((x) => (x.id === m.id ? { ...x, done: !x.done } : x)))} />
            <span className={cx('min-w-0 flex-1 break-words text-[15px]', m.done && 'text-[var(--text-3)] line-through')}>{m.title}</span>
            <button
              type="button"
              className="min-h-12 px-2 text-[13px] text-[var(--text-2)]"
              onClick={() =>
                askDate({ title: m.title, value: m.dueDate ?? '', button: 'Save', allowNone: true, done: (v) => setMilestones(project.milestones.map((x) => (x.id === m.id ? { ...x, dueDate: v || undefined } : x))) })
              }
            >
              {m.dueDate ? friendlyDay(m.dueDate) : 'Date'}
            </button>
            <PaperButton square variant="quiet" aria-label="Remove milestone" icon={<X size={16} />} onClick={() => setMilestones(project.milestones.filter((x) => x.id !== m.id))} />
          </div>
        ))}
        <PaperRow
          icon={<Plus size={18} />}
          label="Add a milestone…"
          onClick={() => askText({ title: 'New milestone', button: 'Save', done: (v) => v.trim() && setMilestones([...project.milestones, { id: newId(), title: v.trim(), done: false }]) })}
        />
      </PaperGroup>

      <PaperGroup title="Tasks">
        {mine.map((t) => (
          <TaskRow key={t.id} task={t} project={project} />
        ))}
        <div className="p-2">
          <PaperAdd placeholder="Add a task…" label="Add a task to this project" onAdd={(title) => void createTask({ title, projectId: project.id })} />
        </div>
      </PaperGroup>

      <PaperGroup title="Linked">
        {boards.map((b) => (
          <PaperRow key={b.id} icon={<LayoutGrid size={17} />} label={b.name} value="Board" onClick={() => nav(`/board/${b.id}`)} />
        ))}
        {docs.map((d) => (
          <PaperRow key={d.id} icon={<FileText size={17} />} label={d.title} value="Document" onClick={() => nav(`/doc/${d.id}`)} />
        ))}
        {notes.map((n) => (
          <PaperRow key={n.id} icon={<NotebookText size={17} />} label={n.title || 'Untitled note'} value="Note" onClick={() => nav(`/documents?tab=notes&note=${n.id}`)} />
        ))}
        <PaperRow icon={<Plus size={17} />} label="New board for this project" onClick={() => void createBoard({ name: `${project.name} board`, projectId: project.id }).then((b) => nav(`/board/${b.id}`))} />
        <PaperRow icon={<LayoutGrid size={17} />} label="Place on a board…" onClick={() => setPlaceOpen(true)} />
      </PaperGroup>

      <PaperGroup>
        <PaperRow danger icon={<Trash2 size={17} />} label="Delete project" onClick={() => void removeProject(project).then((ok) => ok && nav('/projects'))} />
      </PaperGroup>
      <PickerDialog
        open={placeOpen}
        title="Place project card on which board?"
        items={allBoards.map((b) => ({ id: b.id, title: b.name }))}
        onClose={() => setPlaceOpen(false)}
        onPick={async (boardId) => {
          setPlaceOpen(false)
          const objs = await db.canvasObjects.where('ownerId').equals(boardId).toArray()
          const z = objs.reduce((m, o) => Math.max(m, o.z), 0) + 1
          const y = objs.length ? objs.reduce((m, o) => Math.max(m, o.y + o.height), -Infinity) + 60 : 0
          await db.canvasObjects.add(makeObject('project', boardId, z, { x: 0, y, ...DEFAULT_SIZES.project! }, { refId: project.id }))
          toast('Project card placed', 'success', { action: { label: 'Open board', run: () => nav(`/board/${boardId}`) } })
        }}
      />
    </PaperPage>
  )
}
