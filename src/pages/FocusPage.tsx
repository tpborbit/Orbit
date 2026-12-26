import { useEffect, useMemo, useState } from 'react'
import { useLiveQuery } from 'dexie-react-hooks'
import { addDays, format } from 'date-fns'
import { ChevronLeft, ChevronRight, Clapperboard, Pause, Play, RotateCcw, Settings2, SkipForward } from 'lucide-react'
import { db } from '../db/db'
import { updateSettings } from '../db/repo'
import type { FocusMode, FocusPrefs } from '../db/types'
import { Page, PageHeader, Section } from '../components/Page'
import { Field, GlassButton, GlassDialog, GlassPanel, GlassSegmentedControl, toast } from '../components/glass'
import { PickerDialog } from '../components/Picker'
import { MODE_LABEL, modeMinutes, useFocus } from '../stores/focus'
import { BreakCards } from '../features/cards/FlashcardsCard'
import { useSettings } from '../stores/settings'
import { elapsed, remaining } from '../lib/timer'
import { cx, formatClock, formatMinutes, fromDateKey, toDateKey } from '../lib/util'
import { CafeMode } from '../features/cafe/CafeMode'

const TAB_KEY = 'orbit-focus-tab'

const MODE_COLOR: Record<FocusMode, string> = { focus: 'var(--accent)', short_break: '#34c759', long_break: '#30b0c7' }

function Ring({ progress, color, children }: { progress: number; color: string; children: React.ReactNode }) {
  const r = 120
  const c = 2 * Math.PI * r
  return (
    <div className="relative mx-auto aspect-square w-full max-w-[340px]">
      <svg viewBox="0 0 280 280" className="h-full w-full -rotate-90">
        <circle cx="140" cy="140" r={r} fill="none" stroke="var(--hover)" strokeWidth="14" />
        <circle
          cx="140"
          cy="140"
          r={r}
          fill="none"
          stroke={color}
          strokeWidth="14"
          strokeLinecap="round"
          strokeDasharray={c}
          strokeDashoffset={c * (1 - progress)}
          style={{ transition: 'stroke-dashoffset 260ms linear, stroke 300ms ease', filter: `drop-shadow(0 0 10px color-mix(in srgb, ${color} 33%, transparent))` }}
        />
      </svg>
      <div className="absolute inset-0 flex flex-col items-center justify-center">{children}</div>
    </div>
  )
}

export function FocusPage() {
  const s = useFocus()
  const settings = useSettings()
  const prefs = settings.focus
  const tasks = useLiveQuery(() => db.tasks.filter((t) => t.status === 'todo' || t.status === 'in_progress').toArray(), []) ?? []
  const projects = useLiveQuery(() => db.projects.toArray(), []) ?? []
  const videos = useLiveQuery(() => db.videos.toArray(), []) ?? []
  const [day, setDay] = useState(toDateKey())
  const sessions = useLiveQuery(() => db.focusSessions.where('date').equals(day).toArray(), [day]) ?? []
  const [settingsOpen, setSettingsOpen] = useState(false)
  const [tab, setTab] = useState<'timer' | 'cafe'>(() => {
    try {
      return localStorage.getItem(TAB_KEY) === 'cafe' ? 'cafe' : 'timer'
    } catch {
      return 'timer'
    }
  })
  // the iPad's native Focus page opens Café straight away
  useEffect(() => {
    const go = () => setTab('cafe')
    window.addEventListener('orbit:cafe', go)
    return () => window.removeEventListener('orbit:cafe', go)
  }, [])
  const pickTab = (v: 'timer' | 'cafe') => {
    setTab(v)
    try {
      localStorage.setItem(TAB_KEY, v)
    } catch {
      /* private mode */
    }
  }
  const [videoPick, setVideoPick] = useState(false)
  const t = s.timer
  const rem = remaining(t, s.now)
  const progress = t.plannedMs ? Math.min(1, elapsed(t, s.now) / t.plannedMs) : 0
  const color = MODE_COLOR[t.mode]
  const linkedTask = t.taskId ? tasks.find((x) => x.id === t.taskId) : undefined
  const focusSessions = sessions.filter((x) => x.mode === 'focus')
  const focusMin = focusSessions.reduce((a, x) => a + x.elapsedMs, 0) / 60000
  const completed = focusSessions.filter((x) => x.status === 'completed').length
  const sorted = useMemo(() => [...sessions].sort((a, b) => b.startedAt - a.startedAt), [sessions])
  const taskTitle = (id?: string) => (id ? (tasks.find((x) => x.id === id)?.title ?? 'Task') : null)
  const locked = t.status !== 'idle'

  const applyPreset = (preset: FocusPrefs['preset']) => {
    const p = preset === '25/5' ? { focusMin: 25, shortBreakMin: 5 } : preset === '50/10' ? { focusMin: 50, shortBreakMin: 10 } : {}
    void updateSettings({ focus: { ...prefs, ...p, preset } })
  }

  return (
    <Page>
      <PageHeader
        title="Focus"
        actions={
          <>
            <GlassButton variant="glass" icon={<Clapperboard size={17} />} onClick={() => setVideoPick(true)}>
              Study With Me
            </GlassButton>
            <GlassButton variant="glass" iconOnly aria-label="Timer settings" icon={<Settings2 size={18} />} onClick={() => setSettingsOpen(true)} />
          </>
        }
      />
      <div className="mb-4">
        <GlassSegmentedControl
          label="Focus style"
          value={tab}
          onChange={pickTab}
          options={[
            { value: 'timer', label: 'Timer' },
            { value: 'cafe', label: '☕ Café' },
          ]}
        />
      </div>
      {tab === 'cafe' && <CafeMode />}
      <div className={cx('grid grid-cols-[minmax(0,1fr)] gap-5', tab === 'timer' ? 'lg:grid-cols-[minmax(0,1fr)_360px]' : 'mt-5 max-w-[720px]')}>
        {tab === 'timer' && (
        <GlassPanel large className="flex min-w-0 flex-col items-center gap-5 p-4 sm:p-8" data-testid="focus-timer-panel">
          <div className="max-w-full overflow-x-auto">
          <GlassSegmentedControl
            label="Mode"
            value={t.mode}
            onChange={(m) => void s.setMode(m)}
            options={(['focus', 'short_break', 'long_break'] as FocusMode[]).map((m) => ({ value: m, label: MODE_LABEL[m] }))}
          />
          </div>
          <Ring progress={progress} color={color}>
            <div className="text-[13px] font-semibold tracking-wider uppercase" style={{ color }}>
              {t.status === 'paused' ? 'Paused' : MODE_LABEL[t.mode]}
            </div>
            <div className="text-[64px] leading-none font-light tabular-nums sm:text-[76px]" data-testid="timer-display" aria-live="off">
              {formatClock(rem)}
            </div>
            <div className="mt-2 text-[13px] text-[var(--text-2)]">
              {t.mode === 'focus' ? `Session ${t.focusCount + 1} · long break after ${prefs.sessionsBeforeLong}` : 'Rest your eyes'}
            </div>
          </Ring>
          <div className="flex items-center gap-3">
            <GlassButton variant="glass" iconOnly size="lg" aria-label="Reset" icon={<RotateCcw size={20} />} disabled={t.status === 'idle'} onClick={() => void s.reset()} />
            {t.status === 'running' ? (
              <GlassButton variant="primary" size="lg" className="w-40" icon={<Pause size={20} />} onClick={s.pause} data-testid="pause">
                Pause
              </GlassButton>
            ) : t.status === 'paused' ? (
              <GlassButton variant="primary" size="lg" className="w-40" icon={<Play size={20} />} onClick={s.resume} data-testid="resume">
                Resume
              </GlassButton>
            ) : (
              <GlassButton
                variant="primary"
                size="lg"
                className="w-40"
                icon={<Play size={20} />}
                onClick={() => {
                  s.start()
                  if (prefs.notifications && 'Notification' in window && Notification.permission === 'default') void Notification.requestPermission()
                }}
                data-testid="start"
              >
                Start
              </GlassButton>
            )}
            <GlassButton
              variant="glass"
              iconOnly
              size="lg"
              aria-label="Skip to next mode"
              icon={<SkipForward size={20} />}
              onClick={() => void s.setMode(t.mode === 'focus' ? (t.focusCount + 1 >= prefs.sessionsBeforeLong ? 'long_break' : 'short_break') : 'focus')}
            />
          </div>
          <div className="grid w-full max-w-lg min-w-0 grid-cols-[minmax(0,1fr)] gap-3 sm:grid-cols-[repeat(2,minmax(0,1fr))]">
            <Field label="Working on">
              <select className="field" value={t.taskId ?? ''} disabled={locked} onChange={(e) => {
                const task = tasks.find((x) => x.id === e.target.value)
                s.setLink({ taskId: e.target.value || undefined, projectId: task?.projectId ?? t.projectId, subject: task?.subject ?? t.subject })
              }}>
                <option value="">No task</option>
                {tasks.map((x) => (
                  <option key={x.id} value={x.id}>
                    {x.title}
                  </option>
                ))}
              </select>
            </Field>
            <Field label="Project / subject">
              <select className="field" value={t.projectId ?? ''} disabled={locked} onChange={(e) => s.setLink({ projectId: e.target.value || undefined })}>
                <option value="">None</option>
                {projects.map((p) => (
                  <option key={p.id} value={p.id}>
                    {p.icon} {p.name}
                  </option>
                ))}
              </select>
            </Field>
          </div>
          {locked && <p className="-mt-2 text-[12px] text-[var(--text-3)]">Links are fixed for a running session so time is recorded against the right task.</p>}
          {linkedTask && <p className="text-[13px] text-[var(--text-2)]">Time from completed and interrupted focus sessions is added to “{linkedTask.title}”.</p>}
        </GlassPanel>
        )}
        {t.mode !== 'focus' && <BreakCards />}

        <div>
          <Section title="Presets">
            <GlassPanel className="p-3">
              <GlassSegmentedControl
                className="w-full"
                value={prefs.preset}
                onChange={applyPreset}
                options={[
                  { value: '25/5', label: '25 / 5' },
                  { value: '50/10', label: '50 / 10' },
                  { value: 'custom', label: 'Custom' },
                ]}
              />
              <div className="mt-2 text-[12px] text-[var(--text-2)]">
                Focus {prefs.focusMin}m · short break {prefs.shortBreakMin}m · long break {prefs.longBreakMin}m every {prefs.sessionsBeforeLong}
              </div>
            </GlassPanel>
          </Section>
          <Section
            title="Focus log"
            action={
              <div className="flex items-center gap-1">
                <GlassButton iconOnly size="sm" aria-label="Previous day" icon={<ChevronLeft size={17} />} onClick={() => setDay(toDateKey(addDays(fromDateKey(day), -1)))} />
                <span className="w-24 text-center text-[13px] font-medium">{day === toDateKey() ? 'Today' : format(fromDateKey(day), 'EEE d MMM')}</span>
                <GlassButton iconOnly size="sm" aria-label="Next day" icon={<ChevronRight size={17} />} disabled={day >= toDateKey()} onClick={() => setDay(toDateKey(addDays(fromDateKey(day), 1)))} />
              </div>
            }
          >
            <GlassPanel className="p-4">
              <div className="mb-3 grid grid-cols-2 gap-3">
                <div>
                  <div className="text-[26px] font-semibold tabular-nums" data-testid="focus-today">
                    {formatMinutes(focusMin)}
                  </div>
                  <div className="text-[12px] text-[var(--text-2)]">focused</div>
                </div>
                <div>
                  <div className="text-[26px] font-semibold tabular-nums">{completed}</div>
                  <div className="text-[12px] text-[var(--text-2)]">sessions completed</div>
                </div>
              </div>
              <div className="flex flex-col gap-1">
                {!sorted.length && <div className="py-4 text-center text-[13px] text-[var(--text-2)]">No sessions recorded.</div>}
                {sorted.map((x) => (
                  <div key={x.id} className="flex items-center gap-3 rounded-[10px] px-2 py-1.5 text-[13px]" data-testid="session-row">
                    <span className="h-2 w-2 shrink-0 rounded-full" style={{ background: MODE_COLOR[x.mode] }} />
                    <span className="w-12 shrink-0 tabular-nums text-[var(--text-2)]">{format(x.startedAt, 'HH:mm')}</span>
                    <span className="min-w-0 flex-1 truncate">{taskTitle(x.taskId) ?? x.note ?? MODE_LABEL[x.mode]}{x.cafe ? ' ☕' : ''}</span>
                    <span className="tabular-nums">{formatMinutes(x.elapsedMs / 60000)}</span>
                    <span className={cx('text-[11px]', x.status === 'completed' ? 'text-[var(--success)]' : 'text-[var(--text-3)]')}>{x.status === 'completed' ? '✓' : 'stopped'}</span>
                  </div>
                ))}
              </div>
            </GlassPanel>
          </Section>
        </div>
      </div>

      <FocusSettingsDialog open={settingsOpen} onClose={() => setSettingsOpen(false)} prefs={prefs} />
      <PickerDialog
        open={videoPick}
        title="Play a Study With Me video"
        items={videos.map((v) => ({ id: v.id, title: v.title, subtitle: v.channel }))}
        onClose={() => setVideoPick(false)}
        emptyText="Add videos in Study With Me first."
        onPick={(id) => {
          setVideoPick(false)
          useFocus.getState().openVideo(id, videos.map((v) => v.id))
        }}
      />
      <p className="mt-6 text-center text-[12px] text-[var(--text-3)]">
        The timer is calculated from timestamps, so it stays accurate when you switch apps or reload. On iPad, Safari may not play sounds or show notifications while Samut is in the background.
      </p>
    </Page>
  )
}

function FocusSettingsDialog({ open, onClose, prefs }: { open: boolean; onClose: () => void; prefs: FocusPrefs }) {
  const [p, setP] = useState(prefs)
  const timerIdle = useFocus((s) => s.timer.status === 'idle')
  const num = (k: keyof FocusPrefs, min: number, max: number) => (
    <input
      type="number"
      min={min}
      max={max}
      className="field"
      value={p[k] as number}
      onChange={(e) => setP({ ...p, [k]: Math.min(max, Math.max(min, Number(e.target.value) || min)), preset: k === 'sessionsBeforeLong' || k === 'longBreakMin' ? p.preset : 'custom' })}
    />
  )
  return (
    <GlassDialog
      open={open}
      onClose={onClose}
      title="Timer settings"
      width={460}
      footer={
        <>
          <GlassButton onClick={onClose}>Cancel</GlassButton>
          <GlassButton
            variant="primary"
            onClick={async () => {
              const next = { ...p }
              if (next.notifications) {
                const ok = 'Notification' in window && (Notification.permission === 'granted' || (await Notification.requestPermission()) === 'granted')
                if (!ok) {
                  toast('Notifications are not available or were not allowed. Samut will use in-app alerts and sound.', 'info')
                  next.notifications = false
                }
              }
              await updateSettings({ focus: next })
              if (!timerIdle) toast('New durations apply from the next session.', 'info')
              onClose()
            }}
          >
            Save
          </GlassButton>
        </>
      }
    >
      <div className="grid grid-cols-2 gap-3">
        <Field label="Focus (min)">{num('focusMin', 1, 240)}</Field>
        <Field label="Short break (min)">{num('shortBreakMin', 1, 60)}</Field>
        <Field label="Long break (min)">{num('longBreakMin', 1, 120)}</Field>
        <Field label="Sessions before long break">{num('sessionsBeforeLong', 1, 12)}</Field>
      </div>
      <div className="mt-4 flex flex-col gap-3 text-[14px]">
        <label className="flex items-center gap-2">
          <input type="checkbox" className="h-5 w-5 accent-[var(--accent)]" checked={p.autoStartBreak !== false} onChange={(e) => setP({ ...p, autoStartBreak: e.target.checked })} data-testid="auto-break" />
          Start the break automatically when focus ends
        </label>
        <label className="flex items-center gap-2">
          <input type="checkbox" className="h-5 w-5 accent-[var(--accent)]" checked={p.autoStartNext} onChange={(e) => setP({ ...p, autoStartNext: e.target.checked })} />
          Start the next focus automatically after a break
        </label>
        <label className="flex items-center gap-2">
          <input type="checkbox" className="h-5 w-5 accent-[var(--accent)]" checked={p.sound} onChange={(e) => setP({ ...p, sound: e.target.checked })} />
          Play a chime when a session ends
        </label>
        <label className="flex items-center gap-2">
          <input type="checkbox" className="h-5 w-5 accent-[var(--accent)]" checked={p.notifications} onChange={(e) => setP({ ...p, notifications: e.target.checked })} />
          Show a browser notification (asks permission)
        </label>
        <p className="text-[12px] text-[var(--text-3)]">Current mode durations: focus {modeMinutes('focus', p)}m, short {modeMinutes('short_break', p)}m, long {modeMinutes('long_break', p)}m.</p>
      </div>
    </GlassDialog>
  )
}
