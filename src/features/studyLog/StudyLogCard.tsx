import { useState } from 'react'
import { useLiveQuery } from 'dexie-react-hooks'
import { CheckCircle2, Layers, Timer, X } from 'lucide-react'
import { db } from '../../db/db'
import { PaperSection, PaperSheet } from '../../app/paper'
import { fromDateKey, toDateKey } from '../../lib/util'
import { format } from 'date-fns'
import { addLearned, recentLearned, removeLearned } from './studyLog'

/** Today › Study log: today's focus, cards and tasks, "What did you learn today?", and yesterday's lines back
 *  (iPad: ShellStudyLog.swift) */
export function StudyLog() {
  const today = toDateKey()
  const yesterday = toDateKey(new Date(Date.now() - 86_400_000))
  const days = useLiveQuery(() => recentLearned(14), []) ?? []
  const focusMs = useLiveQuery(async () => (await db.focusSessions.where('date').equals(today).toArray()).filter((s) => s.mode === 'focus').reduce((n, s) => n + s.elapsedMs, 0), [today]) ?? 0
  const cards = useLiveQuery(() => db.cards.filter((c) => c.reviewedOn === today).count(), [today]) ?? 0
  const done = useLiveQuery(() => db.tasks.filter((t) => t.status === 'done' && !!t.completedAt && toDateKey(new Date(t.completedAt)) === today).count(), [today]) ?? 0
  const [text, setText] = useState('')
  const [history, setHistory] = useState(false)
  const mine = days.find((d) => d.date === today)?.items ?? []
  const before = days.find((d) => d.date === yesterday)?.items ?? []
  const all = days.reduce((n, d) => n + d.items.length, 0)
  const mins = Math.floor(focusMs / 60000)
  const fact = (icon: React.ReactNode, value: string, what: string) => (
    <span className="flex items-baseline gap-1.5">
      <span className="self-center text-[var(--accent-text)]">{icon}</span>
      <span className="text-[15px] font-semibold">{value}</span>
      <span className="text-[13px] text-[var(--text-2)]">{what}</span>
    </span>
  )
  const submit = () => {
    if (!text.trim()) return
    void addLearned(text)
    setText('')
  }
  return (
    <PaperSection title="Study log" testid="study-log" action={all > mine.length ? { label: 'Last 2 weeks', onClick: () => setHistory(true) } : undefined}>
      <div className="flex flex-col gap-2">
        <div className="flex flex-wrap gap-x-5 gap-y-1">
          {fact(<Timer size={14} />, mins >= 60 ? `${Math.floor(mins / 60)}h ${mins % 60}m` : `${mins}m`, 'focused')}
          {fact(<Layers size={14} />, String(cards), cards === 1 ? 'card' : 'cards')}
          {fact(<CheckCircle2 size={14} />, String(done), done === 1 ? 'task done' : 'tasks done')}
        </div>
        {mine.map((l, i) => (
          <div key={i} className="flex items-center gap-2 text-[15px]">
            <span className="font-bold text-[var(--accent-text)]">•</span>
            <span className="min-w-0 flex-1 break-words">{l}</span>
            <button type="button" aria-label={`Remove “${l}”`} className="flex h-12 w-10 shrink-0 items-center justify-center text-[var(--text-3)]" onClick={() => void removeLearned(today, i)}>
              <X size={14} />
            </button>
          </div>
        ))}
        <form
          onSubmit={(e) => {
            e.preventDefault()
            submit()
          }}
        >
          <input
            value={text}
            onChange={(e) => setText(e.target.value)}
            onBlur={submit}
            enterKeyHint="done"
            placeholder={mine.length ? 'Something else you learned…' : 'What did you learn today? One line is enough…'}
            aria-label="What you learned"
            className="pp-field w-full"
            data-testid="study-log-add"
          />
        </form>
        {before.length > 0 && (
          <div>
            <div className="mb-1 text-[12px] font-semibold text-[var(--text-3)]">Yesterday — still remember?</div>
            {before.slice(0, 4).map((l, i) => (
              <div key={i} className="text-[14px] text-[var(--text-2)]">
                • {l}
              </div>
            ))}
          </div>
        )}
      </div>
      <PaperSheet open={history} onClose={() => setHistory(false)} title="What you learned" confirm={{ label: 'Done', onClick: () => setHistory(false) }} width={460}>
        {days.map((d) => (
          <div key={d.date}>
            <div className="text-[13px] font-semibold">{format(fromDateKey(d.date), 'EEEE d MMM')}</div>
            {d.items.map((l, i) => (
              <div key={i} className="text-[14px] text-[var(--text-2)]">
                • {l}
              </div>
            ))}
          </div>
        ))}
      </PaperSheet>
    </PaperSection>
  )
}
