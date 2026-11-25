import { useEffect, useRef, useState } from 'react'
import { useLiveQuery } from 'dexie-react-hooks'
import { ChevronLeft, CloudRain, Coffee, Flame, Music, Pause, Play, Square, Volume2 } from 'lucide-react'
import { db } from '../../db/db'
import { setTaskDone } from '../../db/repo'
import { GlassButton, GlassPanel, confirmDialog } from '../../components/glass'
import { PickerDialog } from '../../components/Picker'
import { CUP_MINUTES, UNLIMITED_MS, useFocus, type CupSize, type DrinkId } from '../../stores/focus'
import { elapsed, remaining } from '../../lib/timer'
import { cx, formatClock, formatMinutes } from '../../lib/util'
import { CafeRoom, Cup, DRINKS, PATRONS, PatronFigure, SIZE_LABEL, dayPart } from './art'
import { activeLayers, onAmbienceChange, setLayer, stopAll, type AmbienceKind } from './ambience'

const DRINK_IDS = Object.keys(DRINKS) as DrinkId[]
const SIZES: CupSize[] = ['tall', 'grande', 'venti', 'unlimited']
const NAME_KEY = 'orbit-cafe-name'

type Step = 'welcome' | 'drink' | 'size' | 'ticket'

/**
 * Café mode: order a drink (= pick a session length), say what you will do,
 * then focus in a cosy café while the cup slowly empties. Uses Orbit's focus timer,
 * so sessions appear in the focus log and analytics.
 */
export function CafeMode() {
  const s = useFocus()
  const t = s.timer
  const cafe = s.cafe
  const last = useLiveQuery(() => (cafe ? db.focusSessions.get(cafe.sessionId) : undefined), [cafe?.sessionId])
  const [hour, setHour] = useState(() => new Date().getHours())
  useEffect(() => {
    const i = setInterval(() => setHour(new Date().getHours()), 60_000)
    return () => clearInterval(i)
  }, [])
  const [rain, setRain] = useState(() => activeLayers().includes('rain'))
  useEffect(() => onAmbienceChange(() => setRain(activeLayers().includes('rain'))), [])

  const [aspect, setAspect] = useState(1.5)
  const boxRef = useRef<HTMLDivElement>(null)
  useEffect(() => {
    const el = boxRef.current
    if (!el) return
    const ro = new ResizeObserver(() => setAspect(el.clientWidth / Math.max(1, el.clientHeight)))
    ro.observe(el)
    return () => ro.disconnect()
  }, [])

  const inSession = !!cafe && t.sessionId === cafe.sessionId && t.status !== 'idle'
  const onBreak = !!cafe && t.mode !== 'focus' && t.status !== 'idle' && last?.status === 'completed'
  const done = !!cafe && !inSession && last?.status === 'completed' && s.cafeAcked !== cafe.sessionId
  const otherTimer = !inSession && !onBreak && t.status !== 'idle'

  let body
  if (inSession) body = <Session />
  else if (done) body = <Done />
  else if (onBreak) body = <Break />
  else body = <Order busy={otherTimer} />

  return (
    <div ref={boxRef} className="relative overflow-hidden rounded-[28px] shadow-[0_20px_60px_rgba(0,0,0,0.18)]" style={{ height: 'min(80dvh, 760px)', minHeight: 520 }} data-testid="cafe">
      <CafeRoom part={dayPart(hour)} rain={rain} />
      <Patrons dim={!inSession} aspect={aspect} />
      {body}
    </div>
  )
}

/* -------------------------------- People -------------------------------- */

export function Patrons({ dim, aspect }: { dim: boolean; aspect: number }) {
  // Same 1000×620 space as the room ("slice": narrow screens crop the sides),
  // so place people inside the part that is actually visible.
  const vis = Math.min(1000, 620 * aspect)
  const left = 500 - vis / 2
  const at = (f: number) => left + f * vis
  const spots =
    vis >= 760
      ? [
          { x: at(0.03), y: 300, s: 1.05, flip: false, p: PATRONS[0] },
          { x: at(0.97) - 168, y: 300, s: 1.05, flip: true, p: PATRONS[1] },
          { x: at(0.2), y: 330, s: 0.8, flip: false, p: PATRONS[2] },
          { x: at(0.8) - 128, y: 330, s: 0.8, flip: true, p: PATRONS[3] },
        ]
      : [
          { x: at(0.02), y: 330, s: 0.85, flip: false, p: PATRONS[0] },
          { x: at(0.98) - 136, y: 330, s: 0.85, flip: true, p: PATRONS[3] },
        ]
  return (
    <svg viewBox="0 0 1000 620" preserveAspectRatio="xMidYMid slice" className={cx('pointer-events-none absolute inset-0 h-full w-full transition-opacity duration-500', dim && 'opacity-60')} aria-hidden>
      {spots.map(({ x, y, s, flip, p }) => {
        // keep the label fully inside the visible part of the room
        const label = `${p.name} · ${p.activity}`
        const lw = label.length * 6 + 18
        const cx = Math.max(left + lw / 2 + 6, Math.min(left + vis - lw / 2 - 6, x + 80 * s))
        return (
          <g key={p.name}>
            <g transform={`translate(${x} ${y}) scale(${s})`}>
              <PatronFigure p={p} flip={flip} />
            </g>
            <g transform={`translate(${cx} ${y + 205 * s})`}>
              <rect x={-lw / 2} y="-13" width={lw} height="22" rx="11" fill="#000" opacity="0.35" />
              <text textAnchor="middle" y="3" fontSize="11" fill="#fff" fontFamily="-apple-system, system-ui, sans-serif">
                {label}
              </text>
            </g>
          </g>
        )
      })}
    </svg>
  )
}

/* --------------------------------- Order -------------------------------- */

function Order({ busy }: { busy: boolean }) {
  const cafe = useFocus((x) => x.cafe)
  const startCafe = useFocus((x) => x.startCafe)
  const tasks = useLiveQuery(() => db.tasks.filter((t) => t.status === 'todo' || t.status === 'in_progress').toArray(), []) ?? []
  const [step, setStep] = useState<Step>(cafe ? 'ticket' : 'welcome')
  const [drink, setDrink] = useState<DrinkId | null>(cafe?.drink ?? null)
  const [size, setSize] = useState<CupSize | null>(cafe?.size ?? null)
  const [name, setName] = useState(() => {
    try {
      return localStorage.getItem(NAME_KEY) ?? ''
    } catch {
      return ''
    }
  })
  const [intent, setIntent] = useState('')
  const [taskId, setTaskId] = useState('')

  const start = () => {
    if (!drink || !size) return
    try {
      localStorage.setItem(NAME_KEY, name.trim())
    } catch {
      /* private mode */
    }
    startCafe({ drink, size, name: name.trim(), intent: intent.trim(), taskId: taskId || undefined })
  }

  const panel = (children: React.ReactNode, wide = false) => (
    <div className="absolute inset-0 flex items-center justify-center p-4">
      <GlassPanel large strong className={cx('anim-pop max-h-full w-full overflow-y-auto p-6 sm:p-8', wide ? 'max-w-[640px]' : 'max-w-[460px]')}>
        {children}
      </GlassPanel>
    </div>
  )
  const back = (to: Step) => <GlassButton iconOnly size="sm" aria-label="Back" icon={<ChevronLeft size={20} />} onClick={() => setStep(to)} />

  if (busy)
    return panel(
      <div className="text-center">
        <h2 className="text-[22px] font-semibold">A timer is already running</h2>
        <p className="mt-2 text-[14px] text-[var(--text-2)]">Finish or stop it in the Timer tab, then come back for a drink.</p>
      </div>,
    )

  if (step === 'welcome')
    return panel(
      <div className="flex flex-col items-center text-center">
        <Cup drink="latte" steam size={96} />
        <h2 className="mt-2 text-[28px] font-semibold tracking-tight">Ready to lock in?</h2>
        <p className="mt-1 text-[15px] text-[var(--text-2)]">Order a drink, say what you’ll do, and focus until your cup is empty.</p>
        <GlassButton variant="primary" size="lg" className="mt-5 w-56" onClick={() => setStep('drink')} data-testid="cafe-enter">
          Order a drink
        </GlassButton>
        <p className="mt-3 text-[12px] text-[var(--text-3)]">Tip: turn your sound on for café ambience.</p>
      </div>,
    )

  if (step === 'drink')
    return panel(
      <>
        <div className="mb-4 flex items-center gap-2">
          {back('welcome')}
          <h2 className="text-[22px] font-semibold">What would you like to drink?</h2>
        </div>
        <div className="grid grid-cols-2 gap-3 sm:grid-cols-3">
          {DRINK_IDS.map((d) => (
            <button
              key={d}
              onClick={() => setDrink(d)}
              aria-pressed={drink === d}
              data-testid={`drink-${d}`}
              className={cx('glass-control flex flex-col items-center rounded-[18px] border-2 px-2 pt-2 pb-3 transition-transform', drink === d ? 'scale-[1.03] border-[var(--accent)] bg-[var(--accent-soft)]' : 'border-transparent')}
            >
              <Cup drink={d} size={76} />
              <span className="mt-1 text-[15px] font-semibold">{DRINKS[d].label}</span>
              <span className="text-[12px] text-[var(--text-2)]">{DRINKS[d].note}</span>
            </button>
          ))}
        </div>
        <GlassButton variant="primary" className="mt-5 w-full" disabled={!drink} onClick={() => setStep('size')}>
          {drink ? 'Next' : 'Choose a drink first'}
        </GlassButton>
      </>,
      true,
    )

  if (step === 'size' && drink)
    return panel(
      <>
        <div className="mb-4 flex items-center gap-2">
          {back('drink')}
          <h2 className="text-[22px] font-semibold">What size?</h2>
        </div>
        <div className="grid grid-cols-2 gap-3 sm:grid-cols-4">
          {SIZES.map((z, i) => (
            <button
              key={z}
              onClick={() => setSize(z)}
              aria-pressed={size === z}
              data-testid={`size-${z}`}
              className={cx('glass-control flex flex-col items-center justify-end rounded-[18px] border-2 px-2 pt-3 pb-3', size === z ? 'border-[var(--accent)] bg-[var(--accent-soft)]' : 'border-transparent')}
            >
              <div className="flex h-[110px] items-end">
                <Cup drink={drink} size={[56, 70, 84, 84][i]} />
              </div>
              <span className="mt-1 text-[15px] font-semibold">{SIZE_LABEL[z]}</span>
              <span className="text-[12px] text-[var(--text-2)]">{CUP_MINUTES[z] ? `${CUP_MINUTES[z]} min` : 'until you’re done'}</span>
            </button>
          ))}
        </div>
        <GlassButton variant="primary" className="mt-5 w-full" disabled={!size} onClick={() => setStep('ticket')}>
          {size ? 'Next' : 'Choose a size first'}
        </GlassButton>
      </>,
      true,
    )

  // ticket
  if (!drink || !size) {
    setStep('drink')
    return null
  }
  return panel(
    <>
      <div className="mb-3 flex items-center gap-2">
        {back('size')}
        <h2 className="text-[22px] font-semibold">Your order</h2>
      </div>
      <div className="rounded-[14px] bg-[#fffdf7] p-4 text-[#2b2b2b] shadow-[0_6px_18px_rgba(0,0,0,0.12)]" style={{ transform: 'rotate(-0.6deg)' }} data-testid="cafe-ticket">
        <div className="flex items-center justify-between border-b border-dashed border-black/20 pb-2 font-mono text-[12px] tracking-wider text-black/60 uppercase">
          <span>Orbit café</span>
          <span>Order #{(((cafe?.orderNo ?? 400) % 999) + 1).toString().padStart(3, '0')}</span>
        </div>
        <div className="flex items-center gap-3 py-3">
          <Cup drink={drink} size={54} />
          <div className="min-w-0 flex-1">
            <div className="text-[16px] font-semibold">
              {SIZE_LABEL[size]} {DRINKS[drink].label}
            </div>
            <div className="text-[13px] text-black/55">{CUP_MINUTES[size] ? `${CUP_MINUTES[size]} minutes of focus` : 'no time limit — finish when you’re done'}</div>
          </div>
          <button className="text-[13px] font-medium text-[#0a84ff]" onClick={() => setStep('drink')}>
            Change
          </button>
        </div>
        <label className="block text-[12px] font-semibold tracking-wide text-black/50 uppercase">Name on the cup</label>
        <input className="mb-3 w-full border-b border-black/20 bg-transparent py-1.5 text-[17px] outline-none" placeholder="your name" value={name} onChange={(e) => setName(e.target.value)} aria-label="Name on the cup" />
        <label className="block text-[12px] font-semibold tracking-wide text-black/50 uppercase">I will…</label>
        <textarea
          className="w-full resize-none border-b border-black/20 bg-transparent py-1.5 text-[17px] outline-none"
          style={{ fontFamily: "'Noteworthy','Marker Felt',cursive" }}
          rows={2}
          placeholder="finish chapter 3 notes…"
          value={intent}
          onChange={(e) => setIntent(e.target.value)}
          aria-label="I will"
          data-testid="cafe-intent"
        />
        {tasks.length > 0 && (
          <select
            className="mt-3 w-full rounded-[10px] border border-black/15 bg-white px-2 py-2 text-[14px]"
            value={taskId}
            onChange={(e) => {
              setTaskId(e.target.value)
              const tk = tasks.find((x) => x.id === e.target.value)
              if (tk && !intent.trim()) setIntent(tk.title)
            }}
            aria-label="Link to a task"
          >
            <option value="">Link to an Orbit task (optional)</option>
            {tasks.map((x) => (
              <option key={x.id} value={x.id}>
                {x.title}
              </option>
            ))}
          </select>
        )}
      </div>
      <GlassButton variant="primary" size="lg" className="mt-5 w-full" icon={<Coffee size={18} />} onClick={start} data-testid="cafe-start">
        Start sipping
      </GlassButton>
    </>,
  )
}

/* -------------------------------- Session ------------------------------- */

function cupFill(planned: number, el: number) {
  // unlimited cups drain over ~2 hours, never quite empty
  if (planned >= UNLIMITED_MS) return Math.max(0.1, 1 - el / (120 * 60_000))
  return Math.max(0, 1 - el / planned)
}

function Session() {
  const s = useFocus()
  const t = s.timer
  const cafe = s.cafe!
  const el = elapsed(t, s.now)
  const unlimited = t.plannedMs >= UNLIMITED_MS
  const fill = cupFill(t.plannedMs, el)
  const running = t.status === 'running'
  return (
    <>
      {/* timer + intention */}
      <div className="pointer-events-none absolute inset-x-0 top-[5%] flex flex-col items-center px-4 text-center">
        <div className="glass glass-strong rounded-[22px] px-6 py-3">
          <div className="text-[12px] font-semibold tracking-[0.18em] text-[var(--text-2)] uppercase">{running ? (unlimited ? 'sipping · no time limit' : 'sipping') : 'paused'}</div>
          <div className="text-[54px] leading-none font-light tabular-nums sm:text-[64px]" data-testid="cafe-time">
            {unlimited ? formatClock(el) : formatClock(remaining(t, s.now))}
          </div>
        </div>
      </div>
      {/* your cup on the table + intention note */}
      <div className="absolute inset-x-0 bottom-[11%] flex items-end justify-center gap-6 px-4">
        <div className="relative" data-testid="cafe-cup" data-fill={fill.toFixed(3)}>
          <Cup drink={cafe.drink} fill={fill} steam={running} name={cafe.name || undefined} size={150} />
        </div>
        {cafe.intent && (
          <div className="mb-6 max-w-[220px] rounded-[6px] bg-[#fff8b8] px-4 py-3 text-[#3a3320] shadow-[0_8px_20px_rgba(0,0,0,0.18)]" style={{ transform: 'rotate(2deg)', fontFamily: "'Noteworthy','Marker Felt',cursive" }}>
            <div className="text-[11px] tracking-wide uppercase opacity-60">I will…</div>
            <div className="text-[16px] leading-snug">{cafe.intent}</div>
          </div>
        )}
      </div>
      <Controls />
    </>
  )
}

function Controls({ breakMode }: { breakMode?: boolean }) {
  const s = useFocus()
  const t = s.timer
  const videos = useLiveQuery(() => db.videos.toArray(), []) ?? []
  const [pick, setPick] = useState(false)
  return (
    <>
      <div className="absolute inset-x-0 bottom-3 flex justify-center px-3">
        <div className="glass glass-strong flex max-w-full flex-wrap items-center justify-center gap-1 rounded-[20px] p-1.5">
          {t.status === 'running' ? (
            <GlassButton size="sm" variant="glass" icon={<Pause size={17} />} onClick={s.pause} data-testid="cafe-pause">
              Pause
            </GlassButton>
          ) : (
            <GlassButton size="sm" variant="glass" icon={<Play size={17} />} onClick={s.resume} data-testid="cafe-resume">
              Resume
            </GlassButton>
          )}
          {!breakMode && (
            <GlassButton size="sm" variant="primary" icon={<Coffee size={17} />} onClick={s.finishNow} data-testid="cafe-finish">
              I’m done
            </GlassButton>
          )}
          <GlassButton
            size="sm"
            variant="glass"
            icon={<Square size={15} />}
            onClick={async () => {
              if (breakMode || (await confirmDialog({ title: 'Leave without finishing?', body: 'Time so far is still saved in your focus log (if over 30 seconds).', confirmLabel: 'Leave' }))) void s.reset()
            }}
          >
            {breakMode ? 'Skip break' : 'Stop'}
          </GlassButton>
          <span className="mx-1 h-6 w-px bg-[var(--separator)]" />
          <AmbienceControls />
          <GlassButton size="sm" variant="glass" icon={<Music size={17} />} onClick={() => setPick(true)}>
            Music
          </GlassButton>
        </div>
      </div>
      <PickerDialog
        open={pick}
        title="Play music from Study With Me"
        items={videos.map((v) => ({ id: v.id, title: v.title, subtitle: v.channel }))}
        onClose={() => setPick(false)}
        emptyText="Add a lo‑fi or jazz video in Study With Me first."
        onPick={(id) => {
          setPick(false)
          useFocus.getState().openVideo(id, videos.map((v) => v.id))
        }}
      />
    </>
  )
}

const AMBIENCE: Array<{ k: AmbienceKind; label: string; icon: React.ReactNode }> = [
  { k: 'cafe', label: 'Café', icon: <Coffee size={16} /> },
  { k: 'rain', label: 'Rain', icon: <CloudRain size={16} /> },
  { k: 'fire', label: 'Fire', icon: <Flame size={16} /> },
]
const VOL_KEY = 'orbit-cafe-volume'

function AmbienceControls() {
  const [on, setOn] = useState<AmbienceKind[]>(activeLayers)
  const [vol, setVol] = useState(() => {
    try {
      return Number(localStorage.getItem(VOL_KEY) ?? '0.6') || 0.6
    } catch {
      return 0.6
    }
  })
  useEffect(() => onAmbienceChange(() => setOn(activeLayers())), [])
  return (
    <>
      {AMBIENCE.map((a) => (
        <GlassButton key={a.k} size="sm" variant="glass" icon={a.icon} active={on.includes(a.k)} aria-pressed={on.includes(a.k)} onClick={() => setLayer(a.k, on.includes(a.k) ? 0 : vol)} data-testid={`amb-${a.k}`}>
          {a.label}
        </GlassButton>
      ))}
      <label className="flex shrink-0 items-center gap-1 px-1" title="Ambience volume">
        <Volume2 size={16} className="text-[var(--text-2)]" />
        <input
          type="range"
          min={5}
          max={100}
          value={Math.round(vol * 100)}
          aria-label="Ambience volume"
          className="w-20 accent-[var(--accent)]"
          onChange={(e) => {
            const v = Number(e.target.value) / 100
            setVol(v)
            try {
              localStorage.setItem(VOL_KEY, String(v))
            } catch {
              /* ignore */
            }
            activeLayers().forEach((k) => setLayer(k, v))
          }}
        />
      </label>
    </>
  )
}

/* --------------------------------- Break -------------------------------- */

function Break() {
  const s = useFocus()
  const cafe = s.cafe!
  return (
    <>
      <div className="pointer-events-none absolute inset-x-0 top-[5%] flex flex-col items-center px-4 text-center">
        <div className="glass glass-strong rounded-[22px] px-6 py-3">
          <div className="text-[12px] font-semibold tracking-[0.18em] text-[var(--text-2)] uppercase">{s.timer.status === 'running' ? 'break time' : 'break paused'}</div>
          <div className="text-[54px] leading-none font-light tabular-nums" data-testid="cafe-break-time">
            {formatClock(remaining(s.timer, s.now))}
          </div>
          <div className="text-[13px] text-[var(--text-2)]">Stretch, drink some water, look out the window.</div>
        </div>
      </div>
      <div className="absolute inset-x-0 bottom-[11%] flex justify-center">
        <Cup drink={cafe.drink} fill={0} size={150} />
      </div>
      <Controls breakMode />
    </>
  )
}

/* ---------------------------------- Done -------------------------------- */

function Done() {
  const s = useFocus()
  const cafe = s.cafe!
  const last = useLiveQuery(() => db.focusSessions.get(cafe.sessionId), [cafe.sessionId])
  const task = useLiveQuery(() => (cafe.taskId ? db.tasks.get(cafe.taskId) : undefined), [cafe.taskId])
  const [answered, setAnswered] = useState<'yes' | 'no' | null>(null)
  const ack = () => s.ackCafe(cafe.sessionId)
  const breakReady = s.timer.mode !== 'focus'
  return (
    <div className="absolute inset-0 flex items-center justify-center p-4">
      <GlassPanel large strong className="anim-pop w-full max-w-[440px] p-6 text-center sm:p-8" data-testid="cafe-done">
        <div className="flex justify-center">
          <Cup drink={cafe.drink} fill={0} size={80} />
        </div>
        <h2 className="mt-2 text-[26px] font-semibold">Good job{cafe.name ? `, ${cafe.name}` : ''}!</h2>
        <p className="text-[15px] text-[var(--text-2)]">
          You focused for {formatMinutes((last?.elapsedMs ?? 0) / 60000)} with a {SIZE_LABEL[cafe.size].toLowerCase()} {DRINKS[cafe.drink].label.toLowerCase()}.
        </p>
        {cafe.intent && (
          <div className="mt-4 rounded-[14px] bg-[var(--hover)] p-3 text-left">
            <div className="text-[12px] font-semibold text-[var(--text-2)]">You said you will…</div>
            <div className="text-[15px]">{cafe.intent}</div>
            {answered === null ? (
              <div className="mt-2 flex gap-2">
                <GlassButton
                  size="sm"
                  variant="primary"
                  className="flex-1"
                  onClick={() => {
                    setAnswered('yes')
                    if (task && task.status !== 'done') void setTaskDone(task.id, true)
                  }}
                  data-testid="cafe-did-it"
                >
                  {task ? 'Done — tick the task' : 'Yes, done!'}
                </GlassButton>
                <GlassButton size="sm" className="flex-1" onClick={() => setAnswered('no')}>
                  Not yet
                </GlassButton>
              </div>
            ) : (
              <div className="mt-2 text-[13px] text-[var(--text-2)]">{answered === 'yes' ? (task ? '✓ Task marked as done.' : '✓ Nice work.') : 'No problem — order another cup and keep going.'}</div>
            )}
          </div>
        )}
        <div className="mt-5 flex flex-col gap-2">
          <GlassButton
            variant="primary"
            onClick={() => {
              ack()
              if (breakReady) void s.setMode('focus')
            }}
            data-testid="cafe-next"
          >
            Next cuppa
          </GlassButton>
          {breakReady && (
            <GlassButton
              onClick={() => {
                ack()
                if (s.timer.status === 'idle') s.start()
              }}
            >
              Take a break first
            </GlassButton>
          )}
          <GlassButton
            onClick={() => {
              ack()
              stopAll()
            }}
          >
            Leave the café
          </GlassButton>
        </div>
      </GlassPanel>
    </div>
  )
}
