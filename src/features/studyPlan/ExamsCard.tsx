/* Exams (tasks tagged "exam") on Tasks, as on the iPad (Shell/ShellExams.swift): a row of countdown tiles (the
 * closest in the theme colour, a week or less in red, how much of its study plan is done), tap one for the exam
 * itself. "+ Exam" adds one ("Pharmacology 15 jan", "สอบเภสัช 15 ม.ค.", "อีก 12 วัน"), then asks what it covers. */
import { useState, type ReactNode } from 'react'
import { useNavigate } from 'react-router-dom'
import { useLiveQuery } from 'dexie-react-hooks'
import { create } from 'zustand'
import { format } from 'date-fns'
import { BadgeCheck, BookText, Calendar, CalendarClock, Check, ChevronRight, ClipboardList, FileText, GraduationCap, Layers, Plus, Trash2 } from 'lucide-react'
import { db } from '../../db/db'
import { deleteTask, getSettings, setTaskDone, updateTask } from '../../db/repo'
import type { Task } from '../../db/types'
import { askDate, askText, PaperButton, PaperGroup, PaperSection, PaperSheet, useHold } from '../../app/paper'
import { confirmDialog } from '../../components/glass/confirm'
import { toast } from '../../components/glass/toast'
import { cx, fromDateKey, toDateKey } from '../../lib/util'
import { cardsInfo } from '../cards/summary'
import { openTaskMenu } from '../tasks/taskMenu'
import { catchUpNow } from './autoCatchUp'
import { addExam, daysUntil, isExam, planExam } from './studyPlan'

const useExamSheets = create<{ plan: string | null; past: boolean }>(() => ({ plan: null, past: false }))

/** "+ Exam": its name and date in one line, then what it covers */
export function addExamAsk() {
  askText({
    title: 'New exam',
    placeholder: 'Pharmacology 15 Jan · สอบเภสัช 15 ม.ค. · อีก 12 วัน',
    button: 'Add',
    done: (v) => void addExam(v).then((e) => e && useExamSheets.setState({ plan: e.id })),
  })
}

const live = (t: Task) => t.status !== 'done' && t.status !== 'cancelled'

export function ExamsSection({ tasks, open, onOpen }: { tasks: Task[]; open: string | null; onOpen: (id: string | null) => void }) {
  const today = toDateKey()
  const exams = tasks.filter((t) => isExam(t) && live(t) && t.dueDate && t.dueDate >= today).sort((a, b) => a.dueDate!.localeCompare(b.dueDate!))
  const past = tasks.filter((t) => isExam(t) && t.status !== 'cancelled' && (t.status === 'done' || (t.dueDate && t.dueDate < today))).sort((a, b) => (b.dueDate ?? '').localeCompare(a.dueDate ?? ''))
  const sheets = useExamSheets()
  const planning = tasks.find((t) => t.id === sheets.plan)
  const shown = tasks.find((t) => t.id === open)
  return (
    <PaperSection
      title={exams.length ? `Exams · ${exams.length} coming` : 'Exams'}
      action={past.length ? { label: 'Past exams', onClick: () => useExamSheets.setState({ past: true }) } : undefined}
      testid="exams-card"
    >
      {exams.length ? (
        <div className="no-scrollbar flex items-stretch gap-2.5 overflow-x-auto" data-testid="exams-row">
          {exams.map((e, i) => (
            <ExamTile key={e.id} exam={e} tasks={tasks} first={i === 0} onOpen={() => onOpen(e.id)} />
          ))}
        </div>
      ) : (
        <div className="flex flex-wrap items-center gap-2.5">
          <p className="min-w-52 flex-1 text-[13px] text-[var(--text-2)]">No exams coming. Add one to count down to it and plan what to study.</p>
          <PaperButton icon={<Plus size={16} />} onClick={addExamAsk}>
            Exam
          </PaperButton>
        </div>
      )}
      {shown && !planning && <ExamDetail exam={shown} tasks={tasks} onClose={() => onOpen(null)} onPlan={() => (onOpen(null), useExamSheets.setState({ plan: shown.id }))} />}
      {planning && <PlanExam exam={planning} onClose={() => useExamSheets.setState({ plan: null })} />}
      <PaperSheet open={sheets.past} onClose={() => useExamSheets.setState({ past: false })} title="Past exams" width={460} confirm={{ label: 'Done', onClick: () => useExamSheets.setState({ past: false }) }}>
        <PaperGroup>
          {past.map((e) => (
            <button
              key={e.id}
              type="button"
              className="pp-row"
              onClick={() => {
                useExamSheets.setState({ past: false })
                onOpen(e.id)
              }}
            >
              {e.status === 'done' ? <BadgeCheck size={20} /> : <GraduationCap size={20} />}
              <span className="pp-row-label">
                {e.title}
                <span className="block text-[12px] text-[var(--text-2)]">{e.dueDate ? format(fromDateKey(e.dueDate), 'EEE d MMM yyyy') : ''}</span>
              </span>
              <ChevronRight size={16} />
            </button>
          ))}
        </PaperGroup>
      </PaperSheet>
    </PaperSection>
  )
}

function ExamTile({ exam, tasks, first, onOpen }: { exam: Task; tasks: Task[]; first: boolean; onOpen: () => void }) {
  const nav = useNavigate()
  const n = daysUntil(exam.dueDate!)
  const study = tasks.filter((t) => t.description === `exam:${exam.id}` && t.status !== 'cancelled')
  const done = study.filter((t) => t.status === 'done').length
  // hold (or the pen's button): plan study for it, then everything a task can do
  const hold = useHold((p) => void openTaskMenu(p.el, exam, nav, [{ label: 'Plan study for this exam…', icon: <ClipboardList size={18} />, onClick: () => useExamSheets.setState({ plan: exam.id }) }]))
  const soft = first ? 'text-[var(--on-accent)] opacity-90' : 'text-[var(--text-2)]'
  return (
    <button
      type="button"
      data-testid="exam-tile"
      aria-label={`${exam.title}, ${n === 0 ? 'today' : `${n} days left`}`}
      {...hold}
      onClick={onOpen}
      className={cx('flex min-h-[116px] w-[236px] flex-none flex-col gap-1 p-3 text-left select-none', first ? 'bg-[var(--accent)] text-[var(--on-accent)]' : 'border border-[var(--page-ink,var(--separator))]')}
      style={{ borderRadius: 4 }}
    >
      <span className="flex items-baseline gap-1.5">
        <span className={cx('leading-none font-bold tabular-nums', n === 0 ? 'text-[26px]' : 'text-[34px]', !first && (n <= 7 ? 'text-[var(--danger)]' : 'text-[var(--accent-text)]'))}>{n === 0 ? 'Today' : n}</span>
        <span className={cx('text-[12px] font-medium', soft)}>{n === 0 ? 'good luck!' : n === 1 ? 'day left' : 'days left'}</span>
      </span>
      <span className="line-clamp-2 text-[15px] font-semibold">{exam.title}</span>
      <span className={cx('text-[12px]', soft)}>
        {format(fromDateKey(exam.dueDate!), 'EEE d MMM')}
        {exam.dueTime ? ` · ${exam.dueTime}` : ''}
      </span>
      {study.length ? (
        <span className="mt-auto block w-full">
          <span className="block h-[5px] overflow-hidden rounded-full" style={{ background: first ? 'color-mix(in srgb, var(--on-accent) 30%, transparent)' : 'var(--separator)' }}>
            <span className="block h-full rounded-full" style={{ width: `${(done / study.length) * 100}%`, background: first ? 'var(--on-accent)' : 'var(--accent)' }} />
          </span>
          <span className={cx('text-[11px] font-medium', soft)}>
            {done} of {study.length} studied
          </span>
        </span>
      ) : (
        <span className={cx('text-[12px] font-semibold', !first && 'text-[var(--accent-text)]')}>Plan study ›</span>
      )}
    </button>
  )
}

/** one exam: when, its study plan, the notebooks and decks for it, done / delete */
function ExamDetail({ exam, tasks, onClose, onPlan }: { exam: Task; tasks: Task[]; onClose: () => void; onPlan: () => void }) {
  const nav = useNavigate()
  const study = tasks.filter((t) => t.description === `exam:${exam.id}` && t.status !== 'cancelled').sort((a, b) => (a.dueDate ?? '').localeCompare(b.dueDate ?? ''))
  const docIds = [...new Set(study.map((t) => t.documentId).filter((x): x is string => !!x))]
  const docs = useLiveQuery(async () => (await db.documents.bulkGet(docIds)).filter((d) => !!d), [docIds.join()]) ?? []
  // the decks chosen for it (or named like it) and what's left of them
  const info = useLiveQuery(async () => {
    const all = cardsInfo(await db.cards.toArray(), await db.tasks.toArray(), new Date(), (await getSettings()).newCardsPerDay)
    return { exam: all.exams.find((x) => x.id === exam.id), decks: all.decks }
  }, [exam.id, exam.dueDate, exam.tags.join()])
  const n = exam.dueDate ? daysUntil(exam.dueDate) : NaN
  const when = exam.dueDate ? format(fromDateKey(exam.dueDate), 'EEEE d MMMM yyyy') + (exam.dueTime ? ` · ${exam.dueTime}` : '') : 'No date'
  const said = !exam.dueDate ? when : n < 0 ? `Was on ${when}` : n === 0 ? `Today · ${when}` : n === 1 ? `Tomorrow · ${when}` : `In ${n} days · ${when}`
  const today = toDateKey()
  const done = study.filter((t) => t.status === 'done').length
  const missed = info?.exam?.missed ?? 0
  const perDay = info?.exam?.cardsPerDay ?? 0
  const decks = info?.exam?.decks ?? []
  const row = (key: string, icon: ReactNode, title: string, sub: string | undefined, onClick: () => void, tone?: string) => (
    <button key={key} type="button" className="pp-row" onClick={onClick}>
      <span className={tone}>{icon}</span>
      <span className={cx('pp-row-label', tone)}>
        {title}
        {sub && <span className="block text-[12px] font-normal text-[var(--text-2)]">{sub}</span>}
      </span>
    </button>
  )
  return (
    <PaperSheet open onClose={onClose} title={exam.title} width={500} confirm={{ label: 'Done', onClick: onClose }} testid="exam-detail">
      <PaperGroup>
        {row('date', <Calendar size={20} />, said, 'Tap to change the date', () => askDate({ title: 'Exam date', value: exam.dueDate, done: (d) => void updateTask(exam.id, { dueDate: d }) }), n >= 0 && n <= 7 ? 'text-[var(--danger)]' : undefined)}
      </PaperGroup>
      <PaperGroup title={study.length ? `Study plan · ${done} of ${study.length} done` : 'Study plan'}>
        {study.map((t) => {
          const isDone = t.status === 'done'
          const late = !isDone && !!t.dueDate && t.dueDate < today
          return (
            <button key={t.id} type="button" role="checkbox" aria-checked={isDone} className="pp-row" onClick={() => void setTaskDone(t.id, !isDone)}>
              <span className={cx('pp-tick', isDone && 'pp-on')}>
                <span>{isDone && <Check size={14} strokeWidth={3} />}</span>
              </span>
              <span className={cx('pp-row-label', isDone && 'text-[var(--text-2)]')}>
                {t.title}
                <span className={cx('block text-[12px]', late ? 'text-[var(--warning)]' : 'text-[var(--text-2)]')}>
                  {late ? 'Missed · ' : ''}
                  {t.dueDate ? format(fromDateKey(t.dueDate), 'EEE d MMM') : ''}
                </span>
              </span>
            </button>
          )
        })}
        {missed > 0 && row('fit', <CalendarClock size={20} />, `Fit ${missed === 1 ? 'it' : 'them'} into the days left`, missed === 1 ? '1 study task was left behind' : `${missed} study tasks were left behind`, () => void catchUpNow(), 'text-[var(--accent-text)]')}
        {row('plan', <ClipboardList size={20} />, study.length ? 'Change the plan…' : 'Plan study…', study.length ? undefined : 'Tick the notebooks and decks it covers', onPlan, 'text-[var(--accent-text)]')}
      </PaperGroup>
      {!!docs.length && (
        <PaperGroup title="Notebooks">
          {docs.map((d) => row(d!.id, d!.kind === 'pdf' ? <FileText size={20} /> : <BookText size={20} />, d!.title, `${d!.pages.length} page${d!.pages.length === 1 ? '' : 's'}`, () => (onClose(), nav(`/doc/${d!.id}`))))}
        </PaperGroup>
      )}
      {!!decks.length && (
        <PaperGroup title={perDay > 0 ? `Flashcard decks · about ${perDay} card${perDay === 1 ? '' : 's'} a day` : 'Flashcard decks'}>
          {decks.map((d) => {
            const all = info!.decks.find((x) => x.deck === d.deck)
            const sub = d.left > 0 ? `${d.left} of ${all?.total ?? d.left} still to go before the exam` : all?.due ? `${all.due} to study today · ${all.total} cards` : `${all?.total ?? 0} cards · ready`
            return row(d.deck, <Layers size={20} />, d.deck, sub, () => (onClose(), nav('/')))
          })}
        </PaperGroup>
      )}
      <PaperGroup>
        {row(
          'done',
          <BadgeCheck size={20} />,
          exam.status === 'done' ? 'Not done yet' : 'Mark the exam done',
          undefined,
          () => (void setTaskDone(exam.id, exam.status !== 'done'), onClose()),
          'text-[var(--accent-text)]',
        )}
        {row(
          'delete',
          <Trash2 size={20} />,
          'Delete exam',
          undefined,
          async () => {
            if (!(await confirmDialog({ title: `Delete “${exam.title}”?`, body: study.length ? 'Its study tasks stay in Tasks.' : '', confirmLabel: 'Delete', danger: true }))) return
            onClose()
            void deleteTask(exam.id)
          },
          'text-[var(--danger)]',
        )}
      </PaperGroup>
    </PaperSheet>
  )
}

/** tick the decks and notebooks an exam covers: one "Study …" task each, spread before it (planExam) */
function PlanExam({ exam, onClose }: { exam: Task; onClose: () => void }) {
  const docs = useLiveQuery(() => db.documents.orderBy('updatedAt').reverse().filter((d) => !d.isPlanner).toArray(), []) ?? []
  const decks =
    useLiveQuery(async () => {
      const m = new Map<string, number>()
      for (const c of await db.cards.toArray()) m.set(c.deck, (m.get(c.deck) ?? 0) + 1)
      return [...m].sort((a, b) => a[0].localeCompare(b[0], undefined, { sensitivity: 'base' }))
    }, []) ?? []
  const [picked, setPicked] = useState<string[]>([])
  const [pickedDecks, setDecks] = useState<string[]>([])
  const n = daysUntil(exam.dueDate ?? '')
  const count = picked.length + pickedDecks.length
  const tick = (key: string, on: boolean, icon: ReactNode, title: string, sub: string, toggle: () => void) => (
    <button key={key} type="button" role="checkbox" aria-checked={on} className="pp-row" onClick={toggle}>
      {icon}
      <span className="pp-row-label">
        {title}
        <span className="block text-[12px] text-[var(--text-2)]">{sub}</span>
      </span>
      {on && <Check size={18} className="text-[var(--accent-text)]" />}
    </button>
  )
  const flip = (list: string[], v: string) => (list.includes(v) ? list.filter((x) => x !== v) : [...list, v])
  return (
    <PaperSheet
      open
      onClose={onClose}
      title={exam.title}
      width={460}
      confirm={{
        label: count ? `Plan ${count}` : 'Plan',
        disabled: !count,
        onClick: () => {
          onClose()
          void planExam(exam.id, picked, new Date(), pickedDecks).then((added) => toast(added ? `Added ${added} study task${added === 1 ? '' : 's'} before the exam` : 'Those are already in the plan', 'success'))
        },
      }}
      testid="plan-exam"
    >
      <p className="pp-hint">
        The exam is in {n} day{n === 1 ? '' : 's'}. Tick what it covers.
      </p>
      {!!decks.length && <PaperGroup>{decks.map(([d, total]) => tick(d, pickedDecks.includes(d), <Layers size={20} />, d, `${total} card${total === 1 ? '' : 's'}`, () => setDecks(flip(pickedDecks, d))))}</PaperGroup>}
      <PaperGroup
        title={decks.length ? 'Notebooks' : undefined}
        note={docs.length ? 'Each one becomes a study task, spread evenly from tomorrow; the day before the exam is for revising everything. They show in Today and Tasks. Miss a day, and what’s left moves to the days still free.' : 'Import your lecture PDFs or make notebooks first.'}
      >
        {docs.map((d) => tick(d.id, picked.includes(d.id), d.kind === 'pdf' ? <FileText size={20} /> : <BookText size={20} />, d.title, `${d.pages.length} page${d.pages.length === 1 ? '' : 's'}`, () => setPicked(flip(picked, d.id))))}
      </PaperGroup>
    </PaperSheet>
  )
}
