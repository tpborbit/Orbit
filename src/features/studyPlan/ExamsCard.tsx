import { useState } from 'react'
import { useLiveQuery } from 'dexie-react-hooks'
import { db } from '../../db/db'
import { toast } from '../../components/glass/toast'
import { format } from 'date-fns'
import { Check, ClipboardList, GraduationCap, Plus } from 'lucide-react'
import type { Task } from '../../db/types'
import { GlassButton, GlassDialog, GlassPanel } from '../../components/glass'
import { fromDateKey, toDateKey, cx } from '../../lib/util'
import { addExam, daysUntil, isExam, planExam } from './studyPlan'

/** Today: one small line for the nearest exam (tap → Tasks, where the exams are) */
export function NextExamPill({ tasks, onOpen }: { tasks: Task[]; onOpen: () => void }) {
  const today = toDateKey()
  const next = tasks.filter((t) => isExam(t) && t.status !== 'done' && t.status !== 'cancelled' && t.dueDate && t.dueDate >= today).sort((a, b) => a.dueDate!.localeCompare(b.dueDate!))[0]
  if (!next) return null
  const n = daysUntil(next.dueDate!)
  const study = tasks.filter((t) => t.description === `exam:${next.id}` && t.status !== 'cancelled')
  const done = study.filter((t) => t.status === 'done').length
  return (
    <button onClick={onOpen} data-testid="next-exam-pill" className={cx('flex items-center gap-1.5 rounded-full px-3 py-1.5 text-[13px] font-semibold', n <= 7 ? 'bg-[var(--danger-soft,rgba(220,60,40,.12))] text-[var(--danger)]' : 'bg-[var(--accent-soft)] text-[var(--accent-text)]')}>
      <GraduationCap size={14} />
      {next.title} {n === 0 ? 'today' : n === 1 ? 'tomorrow' : `in ${n} days`}
      {study.length ? ` · ${done} of ${study.length} studied` : ''} ›
    </button>
  )
}

/** Tasks: the exam countdown: one tile per exam coming up, the closest in the accent colour; add "Pharmacology 15 jan" */
export function ExamsCard({ tasks, compact }: { tasks: Task[]; compact?: boolean }) {
  const [text, setText] = useState('')
  const [planning, setPlanning] = useState<Task | null>(null)
  const today = toDateKey()
  const exams = tasks.filter((t) => isExam(t) && t.status !== 'done' && t.status !== 'cancelled' && t.dueDate && t.dueDate >= today).sort((a, b) => a.dueDate!.localeCompare(b.dueDate!))
  if (compact && !exams.length) return null
  return (
    <GlassPanel className={cx('p-3', compact && 'mb-4')} data-testid="exams-card">
      {compact && <div className="mb-2 px-1 text-[12px] font-semibold tracking-[0.14em] text-[var(--text-2)] uppercase">Exams</div>}
      {exams.length ? (
        <div className={cx(compact ? 'no-scrollbar flex gap-2 overflow-x-auto [&>*]:w-[200px] [&>*]:flex-none' : 'mb-3 grid grid-cols-2 gap-2 sm:grid-cols-4')}>
          {(compact ? exams : exams.slice(0, 4)).map((e, i) => {
            const n = daysUntil(e.dueDate!)
            return (
              <div key={e.id} className={cx('rounded-[14px] p-3', i === 0 ? 'bg-[var(--accent)] text-[var(--on-accent)]' : 'bg-[var(--hover)] text-[var(--text)]')}>
                <div className="flex items-baseline gap-1.5">
                  <span className={cx('text-[28px] leading-none font-bold tabular-nums', i !== 0 && n <= 7 && 'text-[var(--danger)]')}>{n === 0 ? 'Today' : n}</span>
                  <span className={cx('text-[12px]', i === 0 ? 'text-[var(--on-accent)] opacity-85' : 'text-[var(--text-2)]')}>{n === 0 ? 'good luck!' : n === 1 ? 'day left' : 'days left'}</span>
                </div>
                <div className="mt-1 line-clamp-2 text-[14px] font-semibold">{e.title}</div>
                <div className={cx('text-[12px]', i === 0 ? 'text-[var(--on-accent)] opacity-85' : 'text-[var(--text-2)]')}>
                  {format(fromDateKey(e.dueDate!), 'EEE d MMM')}
                  {e.dueTime ? ` · ${e.dueTime}` : ''}
                </div>
                <ExamProgress exam={e} tasks={tasks} light={i === 0} />
                <button className={cx('mt-2 flex items-center gap-1 text-[12px] font-semibold', i === 0 ? 'text-[var(--on-accent)]' : 'text-[var(--accent-text)]')} onClick={() => setPlanning(e)}>
                  <ClipboardList size={13} /> Plan study
                </button>
              </div>
            )
          })}
        </div>
      ) : (
        <div className="mb-2 flex items-center gap-2 px-1 py-2 text-[14px] text-[var(--text-2)]">
          <GraduationCap size={16} /> Add your exams to count down to them, like “Pharmacology 15 jan” or “สอบเภสัช 15 ม.ค.”.
        </div>
      )}
      {!compact && <form
        className="flex gap-2"
        onSubmit={async (ev) => {
          ev.preventDefault()
          const v = text.trim()
          if (!v) return
          setText('')
          await addExam(v)
        }}
      >
        <input className="field h-10 flex-1" placeholder="Add an exam and its date…" value={text} onChange={(e) => setText(e.target.value)} aria-label="Add an exam" />
        <GlassButton type="submit" variant="glass" iconOnly aria-label="Add exam" icon={<Plus size={18} />} />
      </form>}
      {planning && <PlanExamDialog exam={planning} onClose={() => setPlanning(null)} />}
    </GlassPanel>
  )
}

/** tick the notebooks an exam covers: one "Study …" task each, spread before it (planExam) */
function PlanExamDialog({ exam, onClose }: { exam: Task; onClose: () => void }) {
  const docs = useLiveQuery(() => db.documents.orderBy('updatedAt').reverse().filter((d) => !d.isPlanner).toArray(), []) ?? []
  const [picked, setPicked] = useState<string[]>([])
  const n = daysUntil(exam.dueDate ?? '')
  return (
    <GlassDialog
      open
      onClose={onClose}
      title={`Plan study · ${exam.title}`}
      footer={
        <>
          <GlassButton variant="ghost" onClick={onClose}>
            Cancel
          </GlassButton>
          <GlassButton
            variant="primary"
            disabled={!picked.length}
            onClick={async () => {
              const added = await planExam(exam.id, picked)
              toast(added ? `Added ${added} study task${added === 1 ? '' : 's'} before the exam` : 'Those notebooks are already in the plan', 'success')
              onClose()
            }}
          >
            Plan {picked.length || ''}
          </GlassButton>
        </>
      }
    >
      <p className="mb-2 text-[13px] text-[var(--text-2)]">
        The exam is in {n} day{n === 1 ? '' : 's'}. Tick what it covers: each becomes a “Study …” task, spread from tomorrow, and the day before is for revising everything.
      </p>
      <div className="max-h-[50vh] overflow-y-auto">
        {docs.map((d) => {
          const on = picked.includes(d.id)
          return (
            <button key={d.id} className="glass-control flex w-full items-center gap-3 rounded-[10px] px-3 py-2 text-left text-[14px]" onClick={() => setPicked(on ? picked.filter((x) => x !== d.id) : [...picked, d.id])}>
              <span className={cx('flex h-5 w-5 items-center justify-center rounded-full border', on ? 'border-[var(--accent)] bg-[var(--accent)] text-white' : 'border-[var(--text-3)]')}>{on && <Check size={13} />}</span>
              <span className="min-w-0 flex-1 truncate">{d.title}</span>
              <span className="text-[12px] text-[var(--text-2)]">{d.pages.length} p.</span>
            </button>
          )
        })}
        {!docs.length && <p className="text-[13px] text-[var(--text-2)]">Import your lecture PDFs or make notebooks first.</p>}
      </div>
    </GlassDialog>
  )
}

/** "3 of 7 studied": the exam's study plan (tasks marked exam:<id>) */
function ExamProgress({ exam, tasks, light }: { exam: Task; tasks: Task[]; light: boolean }) {
  const plan = tasks.filter((t) => t.description === `exam:${exam.id}` && t.status !== 'cancelled')
  if (!plan.length) return null
  const done = plan.filter((t) => t.status === 'done').length
  return (
    <div className="mt-1.5">
      <div className={cx('h-[5px] overflow-hidden rounded-full', light ? 'bg-white/30' : 'bg-[var(--separator)]')}>
        <div className={cx('h-full rounded-full', light ? 'bg-white' : 'bg-[var(--accent)]')} style={{ width: `${(done / plan.length) * 100}%` }} />
      </div>
      <div className={cx('mt-0.5 text-[11px] font-medium', light ? 'text-white/90' : 'text-[var(--text-2)]')}>
        {done} of {plan.length} studied
      </div>
    </div>
  )
}
