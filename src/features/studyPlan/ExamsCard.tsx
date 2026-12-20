import { useState } from 'react'
import { format } from 'date-fns'
import { GraduationCap, Plus } from 'lucide-react'
import type { Task } from '../../db/types'
import { GlassButton, GlassPanel } from '../../components/glass'
import { fromDateKey, toDateKey, cx } from '../../lib/util'
import { addExam, daysUntil, isExam } from './studyPlan'

/** Today's exam countdown: one tile per exam coming up, the closest in the accent colour; add "Pharmacology 15 jan" */
export function ExamsCard({ tasks }: { tasks: Task[] }) {
  const [text, setText] = useState('')
  const today = toDateKey()
  const exams = tasks.filter((t) => isExam(t) && t.status !== 'done' && t.status !== 'cancelled' && t.dueDate && t.dueDate >= today).sort((a, b) => a.dueDate!.localeCompare(b.dueDate!))
  return (
    <GlassPanel className="p-3" data-testid="exams-card">
      {exams.length ? (
        <div className="mb-3 grid grid-cols-2 gap-2 sm:grid-cols-4">
          {exams.slice(0, 4).map((e, i) => {
            const n = daysUntil(e.dueDate!)
            return (
              <div key={e.id} className={cx('rounded-[14px] p-3', i === 0 ? 'bg-[var(--accent)] text-white' : 'bg-[var(--hover)]')}>
                <div className="flex items-baseline gap-1.5">
                  <span className={cx('text-[28px] leading-none font-bold tabular-nums', i !== 0 && n <= 7 && 'text-[var(--danger)]')}>{n === 0 ? 'Today' : n}</span>
                  <span className={cx('text-[12px]', i === 0 ? 'text-white/85' : 'text-[var(--text-2)]')}>{n === 0 ? 'good luck!' : n === 1 ? 'day left' : 'days left'}</span>
                </div>
                <div className="mt-1 line-clamp-2 text-[14px] font-semibold">{e.title}</div>
                <div className={cx('text-[12px]', i === 0 ? 'text-white/85' : 'text-[var(--text-2)]')}>
                  {format(fromDateKey(e.dueDate!), 'EEE d MMM')}
                  {e.dueTime ? ` · ${e.dueTime}` : ''}
                </div>
              </div>
            )
          })}
        </div>
      ) : (
        <div className="mb-2 flex items-center gap-2 px-1 py-2 text-[14px] text-[var(--text-2)]">
          <GraduationCap size={16} /> Add your exams to count down to them, like “Pharmacology 15 jan” or “สอบเภสัช 15 ม.ค.”.
        </div>
      )}
      <form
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
      </form>
    </GlassPanel>
  )
}
