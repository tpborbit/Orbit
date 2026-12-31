/* Insights as on the iPad (Shell/ShellMore.swift): focus over the last 7 / 14 / 30 / 90 days, four numbers, minutes a
 * day, and what the time went to. */
import { useState } from 'react'
import { useNavigate } from 'react-router-dom'
import { useLiveQuery } from 'dexie-react-hooks'
import { addDays, format } from 'date-fns'
import { ChartColumn, Timer } from 'lucide-react'
import { db } from '../db/db'
import { PaperButton, PaperCard, PaperEmpty, PaperHeader, PaperPage, PaperSegmented, PaperStat, PaperStats } from '../app/paper'
import { streak } from '../features/focusRooms/logic'
import { toDateKey } from '../lib/util'
import './insights.css'

const minutes = (ms: number) => {
  const m = Math.round(ms / 60000)
  return m < 60 ? `${m}m` : `${Math.floor(m / 60)}h${m % 60 ? ` ${m % 60}m` : ''}`
}

export function AnalyticsPage() {
  const nav = useNavigate()
  const [days, setDays] = useState<'7' | '14' | '30' | '90'>('14')
  const sessions = useLiveQuery(() => db.focusSessions.toArray(), [])
  const tasks = useLiveQuery(() => db.tasks.toArray(), [])
  const projects = useLiveQuery(() => db.projects.toArray(), [])
  if (!sessions || !tasks || !projects) return null

  const n = Number(days)
  const keys = Array.from({ length: n }, (_, i) => addDays(new Date(), i - (n - 1)))
  const since = toDateKey(keys[0])
  const mine = sessions.filter((s) => s.mode === 'focus' && s.date >= since)
  const by = new Map<string, number>()
  for (const s of mine) by.set(s.date, (by.get(s.date) ?? 0) + s.elapsedMs)
  const values = keys.map((d) => by.get(toDateKey(d)) ?? 0)
  const total = values.reduce((a, b) => a + b, 0)
  const active = values.filter((v) => v > 0).length
  const done = tasks.filter((t) => t.status === 'done' && !!t.completedAt && toDateKey(new Date(t.completedAt)) >= since).length
  const run = streak(sessions)
  const top = Math.max(1, ...values)

  // by what you worked on
  const what = new Map<string, number>()
  for (const s of mine) {
    const name = tasks.find((t) => t.id === s.taskId)?.title ?? (s.subject || projects.find((p) => p.id === s.projectId)?.name || 'Unlabelled')
    what.set(name, (what.get(name) ?? 0) + s.elapsedMs)
  }
  const rows = [...what].sort((a, b) => b[1] - a[1]).slice(0, 8)

  return (
    <PaperPage>
      <PaperHeader
        title="Insights"
        eyebrow={`Last ${n} days`}
        actions={<PaperSegmented label="Range" value={days} onChange={setDays} options={(['7', '14', '30', '90'] as const).map((v) => ({ value: v, label: `${v} days` }))} />}
      />
      <PaperStats>
        <PaperStat label="Focused" value={minutes(total)} onClick={() => nav('/focus')} />
        <PaperStat label="Daily average" value={minutes(total / Math.max(1, active))} note="a study day" onClick={() => nav('/planner')} />
        <PaperStat label="Streak" value={`${run} day${run === 1 ? '' : 's'}`} onClick={() => nav('/planner')} />
        <PaperStat label="Tasks done" value={done} onClick={() => nav('/tasks?view=completed')} />
      </PaperStats>
      {!total ? (
        // no empty charts: what they will show, and how to start
        <PaperEmpty
          icon={<ChartColumn size={28} />}
          title="No focus time yet"
          body="Focus on something for a while and you’ll see your minutes each day here, and what they went to."
          action={
            <PaperButton variant="primary" icon={<Timer size={16} />} onClick={() => nav('/focus')}>
              Open Focus
            </PaperButton>
          }
        />
      ) : (
        <>
          <PaperCard>
            <h2 className="pp-caps">Minutes of focus a day</h2>
            <div className="in-bars" role="img" aria-label={keys.map((d, i) => `${format(d, 'd MMM')}: ${Math.round(values[i] / 60000)} minutes`).join(', ')}>
              {keys.map((d, i) => (
                <span key={i} className={i === n - 1 ? 'in-today' : undefined}>
                  {n <= 14 && <b>{values[i] ? Math.round(values[i] / 60000) : ''}</b>}
                  <i style={{ height: values[i] ? `${Math.max(2, (values[i] / top) * 140)}px` : 2 }} />
                  <small>{n <= 14 ? format(d, 'd') : (n - 1 - i) % (n > 30 ? 15 : 5) === 0 ? format(d, 'd/M') : ''}</small>
                </span>
              ))}
            </div>
          </PaperCard>
          <PaperCard className="in-where">
            <h2 className="pp-caps">Where your focus went</h2>
            {rows.map(([name, ms]) => (
              <div key={name}>
                <div className="in-line">
                  <b>{name}</b>
                  <span>{minutes(ms)}</span>
                </div>
                <div className="in-track">
                  <span style={{ width: `${(ms / rows[0][1]) * 100}%` }} />
                </div>
              </div>
            ))}
          </PaperCard>
        </>
      )}
    </PaperPage>
  )
}
