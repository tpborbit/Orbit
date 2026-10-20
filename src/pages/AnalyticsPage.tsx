import { useMemo, useState } from 'react'
import { useLiveQuery } from 'dexie-react-hooks'
import { addDays, format } from 'date-fns'
import { Bar, BarChart, CartesianGrid, ResponsiveContainer, Tooltip, XAxis, YAxis } from 'recharts'
import { ChartColumn, Info } from 'lucide-react'
import { db } from '../db/db'
import { Page, PageHeader, Section } from '../components/Page'
import { EmptyState, GlassPanel, GlassSegmentedControl, ProgressBar } from '../components/glass'
import { analytics, projectProgress, type Range } from '../lib/metrics'
import { formatMinutes, fromDateKey, toDateKey } from '../lib/util'

type Preset = '7' | '30' | '90' | 'custom'

function Stat({ label, value, hint }: { label: string; value: string; hint: string }) {
  return (
    <GlassPanel className="p-4">
      <div className="text-[12px] font-medium text-[var(--text-2)]">{label}</div>
      <div className="mt-1 text-[28px] font-semibold tabular-nums">{value}</div>
      <div className="mt-1 text-[11px] leading-snug text-[var(--text-3)]">{hint}</div>
    </GlassPanel>
  )
}

function DayBars({ data, dataKey, unit }: { data: Array<Record<string, number | string>>; dataKey: string; unit: string }) {
  const many = data.length > 31
  return (
    <div className="h-56 w-full" role="img" aria-label={`${dataKey} per day`}>
      <ResponsiveContainer>
        <BarChart data={data} margin={{ top: 8, right: 8, left: -18, bottom: 0 }} barCategoryGap={many ? 1 : 4}>
          <CartesianGrid vertical={false} stroke="var(--separator)" />
          <XAxis dataKey="label" tick={{ fontSize: 11, fill: 'var(--text-2)' }} tickLine={false} axisLine={false} interval="preserveStartEnd" minTickGap={16} />
          <YAxis allowDecimals={false} tick={{ fontSize: 11, fill: 'var(--text-2)' }} tickLine={false} axisLine={false} width={44} />
          <Tooltip
            cursor={{ fill: 'var(--hover)' }}
            contentStyle={{ background: 'var(--glass-solid)', border: '1px solid var(--separator)', borderRadius: 12, fontSize: 12, color: 'var(--text)' }}
            formatter={(v) => [`${v} ${unit}`, '']}
            labelFormatter={(l, p) => (p?.[0]?.payload?.full as string) ?? l}
            separator=""
          />
          <Bar dataKey={dataKey} fill="var(--accent)" radius={[4, 4, 0, 0]} maxBarSize={28} />
        </BarChart>
      </ResponsiveContainer>
    </div>
  )
}

export function AnalyticsPage() {
  const [preset, setPreset] = useState<Preset>('7')
  const today = toDateKey()
  const [custom, setCustom] = useState<Range>({ from: toDateKey(addDays(new Date(), -13)), to: today })
  const range: Range = preset === 'custom' ? custom : { from: toDateKey(addDays(new Date(), -(Number(preset) - 1))), to: today }
  const tasks = useLiveQuery(() => db.tasks.toArray(), []) ?? []
  const sessions = useLiveQuery(() => db.focusSessions.toArray(), []) ?? []
  const habits = useLiveQuery(() => db.habits.toArray(), []) ?? []
  const habitLogs = useLiveQuery(() => db.habitLogs.toArray(), []) ?? []
  const projects = useLiveQuery(() => db.projects.filter((p) => p.status !== 'archived').toArray(), []) ?? []
  const a = useMemo(() => analytics({ tasks, sessions, habits, habitLogs, range }), [tasks, sessions, habits, habitLogs, range.from, range.to]) // eslint-disable-line react-hooks/exhaustive-deps
  const chart = a.perDay.map((d) => ({ label: format(fromDateKey(d.date), a.days.length > 14 ? 'd/M' : 'EEE d'), full: format(fromDateKey(d.date), 'EEEE d MMM'), focus: d.focusMinutes, done: d.tasksCompleted }))
  const empty = !tasks.length && !sessions.length && !habits.length

  return (
    <Page>
      <PageHeader title="Analytics" subtitle="Calculated only from data you’ve recorded in Orbit." />
      <div className="mb-5 flex flex-wrap items-center gap-2">
        <GlassSegmentedControl
          value={preset}
          onChange={setPreset}
          options={[
            { value: '7', label: '7 days' },
            { value: '30', label: '30 days' },
            { value: '90', label: '90 days' },
            { value: 'custom', label: 'Custom' },
          ]}
        />
        {preset === 'custom' && (
          <div className="flex items-center gap-2">
            <input type="date" className="field h-9 min-h-9 py-1" value={custom.from} max={custom.to} onChange={(e) => e.target.value && setCustom({ ...custom, from: e.target.value })} aria-label="From" />
            <span className="text-[var(--text-2)]">–</span>
            <input type="date" className="field h-9 min-h-9 py-1" value={custom.to} min={custom.from} onChange={(e) => e.target.value && setCustom({ ...custom, to: e.target.value })} aria-label="To" />
          </div>
        )}
      </div>

      {empty ? (
        <GlassPanel>
          <EmptyState icon={<ChartColumn size={26} />} title="No data yet" body="Complete tasks, run focus sessions and check in habits — your trends will appear here." />
        </GlassPanel>
      ) : (
        <>
          <div className="mb-6 grid grid-cols-2 gap-3 lg:grid-cols-4">
            <Stat label="Tasks completed" value={String(a.completedCount)} hint="Tasks marked done within the range." />
            <Stat
              label="On-time completion"
              value={a.completionRate === null ? '—' : `${Math.round(a.completionRate * 100)}%`}
              hint={a.dueCount ? `${a.dueDoneCount} of ${a.dueCount} tasks due in the range are done.` : 'No tasks were due in this range.'}
            />
            <Stat label="Focus time" value={formatMinutes(a.focusMinutes)} hint="Active (un-paused) time in focus sessions, including stopped ones." />
            <Stat label="Sessions completed" value={`${a.sessionsCompleted}`} hint={`Focus sessions run to the end (of ${a.sessionsTotal} started).`} />
          </div>

          <div className="grid gap-5 lg:grid-cols-2">
            <Section title="Focus minutes per day">
              <GlassPanel className="p-3">
                <DayBars data={chart} dataKey="focus" unit="min" />
              </GlassPanel>
            </Section>
            <Section title="Tasks completed per day">
              <GlassPanel className="p-3">
                <DayBars data={chart} dataKey="done" unit="tasks" />
              </GlassPanel>
            </Section>

            <Section title="Project progress">
              <GlassPanel className="p-4">
                {!projects.length && <div className="text-[13px] text-[var(--text-2)]">No active projects.</div>}
                {projects.map((p) => {
                  const pr = projectProgress(p.id, tasks)
                  return (
                    <div key={p.id} className="mb-3 last:mb-0">
                      <div className="mb-1 flex justify-between text-[13px]">
                        <span className="truncate font-medium">
                          {p.icon} {p.name}
                        </span>
                        <span className="text-[var(--text-2)] tabular-nums">{pr.total ? `${pr.done}/${pr.total} · ${Math.round((pr.ratio ?? 0) * 100)}%` : 'no tasks'}</span>
                      </div>
                      <ProgressBar value={pr.ratio} color={p.color} />
                    </div>
                  )
                })}
                <p className="mt-3 text-[11px] text-[var(--text-3)]">Done tasks ÷ all tasks in the project (cancelled excluded). All-time, not limited to the range.</p>
              </GlassPanel>
            </Section>

            <Section title="Habit consistency" action={<span className="text-[13px] font-semibold">{a.habitConsistency === null ? '—' : `${Math.round(a.habitConsistency * 100)}%`}</span>}>
              <GlassPanel className="p-4">
                {!a.perHabit.length && <div className="text-[13px] text-[var(--text-2)]">No active habits.</div>}
                {a.perHabit.map((h) => (
                  <div key={h.habit.id} className="mb-3 last:mb-0">
                    <div className="mb-1 flex justify-between text-[13px]">
                      <span className="truncate font-medium">{h.habit.name}</span>
                      <span className="text-[var(--text-2)] tabular-nums">
                        {h.done}/{h.expected} days
                      </span>
                    </div>
                    <ProgressBar value={h.ratio} color={h.habit.color} />
                  </div>
                ))}
                <p className="mt-3 text-[11px] text-[var(--text-3)]">Check-ins ÷ days in range, counting each habit only from the day it was created.</p>
              </GlassPanel>
            </Section>
          </div>

          <Section title="Estimated vs actual time" className="mt-1">
            <GlassPanel className="overflow-x-auto p-2">
              {!a.estVsActual.length ? (
                <div className="p-3 text-[13px] text-[var(--text-2)]">No completed tasks with an estimate in this range.</div>
              ) : (
                <table className="w-full text-[13px]">
                  <thead>
                    <tr className="text-left text-[12px] text-[var(--text-2)]">
                      <th className="px-3 py-2 font-medium">Task</th>
                      <th className="px-3 py-2 text-right font-medium">Estimate</th>
                      <th className="px-3 py-2 text-right font-medium">Actual</th>
                      <th className="px-3 py-2 text-right font-medium">Difference</th>
                    </tr>
                  </thead>
                  <tbody>
                    {a.estVsActual.map((r) => {
                      const diff = r.actual - r.estimate
                      return (
                        <tr key={r.task.id} className="border-t hairline">
                          <td className="max-w-[260px] truncate px-3 py-2">{r.task.title}</td>
                          <td className="px-3 py-2 text-right tabular-nums">{formatMinutes(r.estimate)}</td>
                          <td className="px-3 py-2 text-right tabular-nums">{r.actual ? formatMinutes(r.actual) : '—'}</td>
                          <td className="px-3 py-2 text-right tabular-nums text-[var(--text-2)]">{r.actual ? `${diff >= 0 ? '+' : '−'}${formatMinutes(Math.abs(diff))}` : 'not tracked'}</td>
                        </tr>
                      )
                    })}
                  </tbody>
                </table>
              )}
              <p className="flex items-center gap-1.5 px-3 pt-2 pb-1 text-[11px] text-[var(--text-3)]">
                <Info size={12} /> Actual = focus-session time linked to the task + minutes you logged manually.
              </p>
            </GlassPanel>
          </Section>
          <p className="mt-4 text-[12px] text-[var(--text-3)]">Numbers describe activity, not worth — rest, thinking and handwritten work aren’t captured here.</p>
        </>
      )}
    </Page>
  )
}
