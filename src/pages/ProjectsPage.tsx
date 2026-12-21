import { useMemo, useState } from 'react'
import { useNavigate, useParams, useSearchParams } from 'react-router-dom'
import { useLiveQuery } from 'dexie-react-hooks'
import { format } from 'date-fns'
import { ChevronLeft, FolderKanban, LayoutGrid, Minus, Plus, Target, Trash2, X, FileText, NotebookText } from 'lucide-react'
import { db } from '../db/db'
import { createBoard, createProject, createTask, deleteProject } from '../db/repo'
import type { Goal, Project, ProjectStatus } from '../db/types'
import { Page, PageHeader, Section } from '../components/Page'
import { Badge, EmptyState, Field, GlassButton, GlassDialog, GlassPanel, GlassSegmentedControl, ProgressBar, confirmDialog, toast } from '../components/glass'
import { TaskRow } from '../features/tasks/TaskRow'
import { goalProgress, milestoneProgress, projectProgress } from '../lib/metrics'
import { PROJECT_COLORS, cx, fromDateKey, newId, nowIso } from '../lib/util'
import { PickerDialog } from '../components/Picker'
import { makeObject } from '../canvas/store'
import { DEFAULT_SIZES } from '../canvas/nodes'

const STATUS_LABEL: Record<ProjectStatus, string> = { planning: 'Planning', active: 'Active', on_hold: 'On hold', completed: 'Completed', archived: 'Archived' }
const ICONS = ['📁', '📚', '🧪', '📐', '🎯', '💡', '🚀', '🎨', '📝', '🏆', '🧠', '💼']

export function ProjectsPage() {
  const [params, setParams] = useSearchParams()
  const tab = params.get('tab') === 'goals' ? 'goals' : 'projects'
  const nav = useNavigate()
  const projects = useLiveQuery(() => db.projects.toArray(), []) ?? []
  const tasks = useLiveQuery(() => db.tasks.toArray(), []) ?? []
  const [showArchived, setShowArchived] = useState(false)
  const [goalEdit, setGoalEdit] = useState<Goal | 'new' | null>(null)
  const shown = projects.filter((p) => showArchived || p.status !== 'archived').sort((a, b) => a.name.localeCompare(b.name))

  return (
    <Page wide>
      <PageHeader
        title="Projects"
        subtitle="Progress is calculated only from your real tasks and milestones."
        actions={
          tab === 'projects' ? (
            <GlassButton
              variant="primary"
              icon={<Plus size={18} />}
              onClick={async () => {
                const p = await createProject({ name: 'New project', color: PROJECT_COLORS[projects.length % PROJECT_COLORS.length] })
                nav(`/projects/${p.id}`)
              }}
            >
              New project
            </GlassButton>
          ) : (
            <GlassButton variant="primary" icon={<Plus size={18} />} onClick={() => setGoalEdit('new')}>
              New goal
            </GlassButton>
          )
        }
      />
      <GlassSegmentedControl
        className="mb-5"
        value={tab}
        onChange={(t) => setParams(t === 'goals' ? { tab: 'goals' } : {}, { replace: true })}
        options={[
          { value: 'projects', label: 'Projects' },
          { value: 'goals', label: 'Goals' },
        ]}
      />
      {tab === 'projects' ? (
        <>
          {!shown.length ? (
            <GlassPanel>
              <EmptyState icon={<FolderKanban size={26} />} title="No projects yet" body="Group related tasks, boards, documents and notes into a project." />
            </GlassPanel>
          ) : (
            <div className="grid grid-cols-[repeat(auto-fill,minmax(280px,1fr))] gap-4">
              {shown.map((p) => {
                const prog = projectProgress(p.id, tasks)
                return (
                  <button key={p.id} onClick={() => nav(`/projects/${p.id}`)} className="glass glass-control block rounded-[22px] p-4 text-left">
                    <div className="mb-3 flex items-center gap-3">
                      <span className="flex h-11 w-11 items-center justify-center rounded-[14px] text-[22px]" style={{ background: `${p.color}22` }}>
                        {p.icon}
                      </span>
                      <div className="min-w-0 flex-1">
                        <div className="line-clamp-2 text-[16px] leading-snug font-semibold break-words" title={p.name}>{p.name}</div>
                        <Badge color={p.color}>{STATUS_LABEL[p.status]}</Badge>
                      </div>
                    </div>
                    <ProgressBar value={prog.ratio} color={p.color} />
                    <div className="mt-1.5 flex justify-between text-[12px] text-[var(--text-2)]">
                      <span>{prog.total ? `${prog.done}/${prog.total} tasks` : 'No tasks yet'}</span>
                      {p.targetDate && <span>Target {format(fromDateKey(p.targetDate), 'd MMM')}</span>}
                    </div>
                  </button>
                )
              })}
            </div>
          )}
          {projects.some((p) => p.status === 'archived') && (
            <GlassButton variant="ghost" size="sm" className="mt-4" onClick={() => setShowArchived((s) => !s)}>
              {showArchived ? 'Hide archived' : 'Show archived'}
            </GlassButton>
          )}
        </>
      ) : (
        <GoalsView onEdit={setGoalEdit} />
      )}
      {goalEdit && <GoalDialog goal={goalEdit === 'new' ? null : goalEdit} onClose={() => setGoalEdit(null)} />}
    </Page>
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
      <Page>
        <EmptyState icon={<FolderKanban size={26} />} title="Project not found" action={<GlassButton onClick={() => nav('/projects')}>Back</GlassButton>} />
      </Page>
    )
  return <ProjectDetail key={project.id} project={project} />
}

function ProjectDetail({ project }: { project: Project }) {
  const nav = useNavigate()
  const tasks = useLiveQuery(() => db.tasks.where('projectId').equals(project.id).toArray(), [project.id]) ?? []
  const allTasks = useLiveQuery(() => db.tasks.toArray(), []) ?? []
  const boards = useLiveQuery(() => db.boards.where('projectId').equals(project.id).toArray(), [project.id]) ?? []
  const docs = useLiveQuery(() => db.documents.where('projectId').equals(project.id).toArray(), [project.id]) ?? []
  const notes = useLiveQuery(() => db.notes.where('projectId').equals(project.id).toArray(), [project.id]) ?? []
  const allBoards = useLiveQuery(() => db.boards.toArray(), []) ?? []
  const [quick, setQuick] = useState('')
  const [milestone, setMilestone] = useState('')
  const [showDone, setShowDone] = useState(false)
  const [placeOpen, setPlaceOpen] = useState(false)
  const upd = (p: Partial<Project>) => void db.projects.update(project.id, { ...p, updatedAt: nowIso() })
  const prog = projectProgress(project.id, allTasks)
  const ms = milestoneProgress(project)
  const open = useMemo(() => tasks.filter((t) => t.status !== 'done' && t.status !== 'cancelled').sort((a, b) => (a.dueDate ?? '9').localeCompare(b.dueDate ?? '9')), [tasks])
  const done = tasks.filter((t) => t.status === 'done')

  return (
    <Page>
      <GlassButton variant="ghost" size="sm" icon={<ChevronLeft size={18} />} onClick={() => nav('/projects')} className="mb-2 -ml-2">
        Projects
      </GlassButton>
      <div className="mb-5 flex flex-wrap items-start gap-4">
        <select
          aria-label="Icon"
          value={project.icon}
          onChange={(e) => upd({ icon: e.target.value })}
          className="h-16 w-16 cursor-pointer appearance-none rounded-[20px] text-center text-[30px]"
          style={{ background: `${project.color}22` }}
        >
          {ICONS.map((i) => (
            <option key={i}>{i}</option>
          ))}
        </select>
        <div className="min-w-[200px] flex-1" data-testid="project-title">
          <input
            className="w-full bg-transparent text-[28px] font-bold tracking-tight outline-none"
            defaultValue={project.name}
            onBlur={(e) => upd({ name: e.target.value.trim() || 'Untitled project' })}
            aria-label="Project name"
          />
          <div className="mt-1 flex flex-wrap items-center gap-2">
            <select className="field h-8 min-h-8 py-0 text-[13px]" value={project.status} onChange={(e) => upd({ status: e.target.value as ProjectStatus })} aria-label="Status">
              {Object.entries(STATUS_LABEL).map(([k, v]) => (
                <option key={k} value={k}>
                  {v}
                </option>
              ))}
            </select>
            <div className="flex gap-1">
              {PROJECT_COLORS.map((c) => (
                <button key={c} aria-label={`Colour ${c}`} onClick={() => upd({ color: c })} className={cx('h-6 w-6 rounded-full', project.color === c && 'ring-2 ring-offset-2 ring-[var(--accent)]')} style={{ background: c }} />
              ))}
            </div>
          </div>
        </div>
        <div className="flex gap-2">
          <GlassButton variant="glass" icon={<LayoutGrid size={17} />} onClick={() => setPlaceOpen(true)}>
            Place on board
          </GlassButton>
          <GlassButton
            variant="glass"
            iconOnly
            aria-label="Delete project"
            icon={<Trash2 size={17} className="text-[var(--danger)]" />}
            onClick={async () => {
              if (await confirmDialog({ title: `Delete “${project.name}”?`, body: 'Tasks, boards, documents and notes are kept and simply unlinked.', confirmLabel: 'Delete project', danger: true })) {
                await deleteProject(project.id)
                nav('/projects')
              }
            }}
          />
        </div>
      </div>

      <div className="grid gap-4 lg:grid-cols-[1fr_340px]">
        <div>
          <GlassPanel className="mb-4 p-4">
            <div className="mb-2 flex items-baseline justify-between">
              <span className="text-[15px] font-semibold">Progress</span>
              <span className="text-[13px] text-[var(--text-2)]">{prog.total ? `${prog.done} of ${prog.total} tasks (${Math.round((prog.ratio ?? 0) * 100)}%)` : 'Add tasks to track progress'}</span>
            </div>
            <ProgressBar value={prog.ratio} color={project.color} />
            {ms.total > 0 && <div className="mt-2 text-[12px] text-[var(--text-2)]">Milestones: {ms.done}/{ms.total}</div>}
          </GlassPanel>

          <Section title={`Tasks (${open.length} open)`}>
            <GlassPanel className="p-2">
              <form
                className="mb-1 flex gap-2 p-1"
                onSubmit={async (e) => {
                  e.preventDefault()
                  const title = quick.trim()
                  if (!title) return
                  setQuick('') // clear first so fast typing isn't lost
                  await createTask({ title, projectId: project.id })
                }}
              >
                <input className="field h-10 flex-1" placeholder="Add a task to this project" value={quick} onChange={(e) => setQuick(e.target.value)} />
                <GlassButton type="submit" variant="glass" iconOnly aria-label="Add task" icon={<Plus size={18} />} />
              </form>
              {open.map((t) => (
                <TaskRow key={t.id} task={t} project={project} />
              ))}
              {!open.length && <div className="py-6 text-center text-[13px] text-[var(--text-2)]">No open tasks.</div>}
              {done.length > 0 && (
                <>
                  <button className="px-3 py-2 text-[13px] text-[var(--accent-text)]" onClick={() => setShowDone((s) => !s)}>
                    {showDone ? 'Hide' : 'Show'} {done.length} completed
                  </button>
                  {showDone && done.map((t) => <TaskRow key={t.id} task={t} project={project} />)}
                </>
              )}
            </GlassPanel>
          </Section>

          <Section title="Notes">
            <textarea
              className="field min-h-32 w-full"
              defaultValue={project.notes}
              placeholder="Project notes, decisions, links…"
              onBlur={(e) => upd({ notes: e.target.value })}
              aria-label="Project notes"
            />
          </Section>
        </div>

        <div>
          <Section title="Details">
            <GlassPanel className="flex flex-col gap-3 p-4">
              <Field label="Description">
                <textarea className="field min-h-20" defaultValue={project.description} onBlur={(e) => upd({ description: e.target.value })} />
              </Field>
              <div className="grid grid-cols-2 gap-2">
                <Field label="Start">
                  <input type="date" className="field" value={project.startDate ?? ''} onChange={(e) => upd({ startDate: e.target.value || undefined })} />
                </Field>
                <Field label="Target">
                  <input type="date" className="field" value={project.targetDate ?? ''} onChange={(e) => upd({ targetDate: e.target.value || undefined })} />
                </Field>
              </div>
            </GlassPanel>
          </Section>

          <Section title="Milestones">
            <GlassPanel className="p-3">
              {project.milestones.map((m) => (
                <div key={m.id} className="flex items-center gap-2 py-1">
                  <input
                    type="checkbox"
                    className="h-5 w-5 accent-[var(--accent)]"
                    checked={m.done}
                    onChange={(e) => upd({ milestones: project.milestones.map((x) => (x.id === m.id ? { ...x, done: e.target.checked } : x)) })}
                    aria-label={m.title}
                  />
                  <span className={cx('flex-1 text-[14px]', m.done && 'text-[var(--text-3)] line-through')}>{m.title}</span>
                  <input
                    type="date"
                    className="field h-8 min-h-8 w-36 py-0 text-[12px]"
                    value={m.dueDate ?? ''}
                    onChange={(e) => upd({ milestones: project.milestones.map((x) => (x.id === m.id ? { ...x, dueDate: e.target.value || undefined } : x)) })}
                    aria-label="Milestone date"
                  />
                  <GlassButton iconOnly size="sm" aria-label="Remove milestone" icon={<X size={14} />} onClick={() => upd({ milestones: project.milestones.filter((x) => x.id !== m.id) })} />
                </div>
              ))}
              <form
                className="mt-1 flex gap-2"
                onSubmit={(e) => {
                  e.preventDefault()
                  if (!milestone.trim()) return
                  upd({ milestones: [...project.milestones, { id: newId(), title: milestone.trim(), done: false }] })
                  setMilestone('')
                }}
              >
                <input className="field h-9 min-h-9 flex-1 py-1" placeholder="Add milestone" value={milestone} onChange={(e) => setMilestone(e.target.value)} />
                <GlassButton type="submit" iconOnly size="sm" aria-label="Add milestone" icon={<Plus size={16} />} />
              </form>
            </GlassPanel>
          </Section>

          <Section
            title="Boards"
            action={
              <GlassButton
                size="sm"
                variant="ghost"
                icon={<Plus size={15} />}
                onClick={async () => {
                  const b = await createBoard({ name: `${project.name} board`, projectId: project.id })
                  nav(`/board/${b.id}`)
                }}
              >
                New
              </GlassButton>
            }
          >
            <LinkList items={boards.map((b) => ({ id: b.id, label: b.name, icon: <LayoutGrid size={16} />, open: () => nav(`/board/${b.id}`) }))} empty="No linked boards" />
          </Section>
          <Section title="Documents">
            <LinkList items={docs.map((d) => ({ id: d.id, label: d.title, icon: <FileText size={16} />, open: () => nav(`/doc/${d.id}`) }))} empty="Link documents from their Details menu" />
          </Section>
          <Section title="Notes">
            <LinkList items={notes.map((n) => ({ id: n.id, label: n.title || 'Untitled note', icon: <NotebookText size={16} />, open: () => nav(`/documents?tab=notes&note=${n.id}`) }))} empty="No linked notes" />
          </Section>
        </div>
      </div>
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
    </Page>
  )
}

function LinkList({ items, empty }: { items: Array<{ id: string; label: string; icon: React.ReactNode; open: () => void }>; empty: string }) {
  return (
    <GlassPanel className="p-2">
      {items.length ? (
        items.map((i) => (
          <button key={i.id} onClick={i.open} className="glass-control flex h-10 w-full items-center gap-2 rounded-[10px] px-2 text-left text-[14px]">
            <span className="text-[var(--text-2)]">{i.icon}</span>
            <span className="truncate">{i.label}</span>
          </button>
        ))
      ) : (
        <div className="px-2 py-3 text-[13px] text-[var(--text-2)]">{empty}</div>
      )}
    </GlassPanel>
  )
}
