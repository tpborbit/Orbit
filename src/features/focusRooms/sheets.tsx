/* What opens from the focus rooms: the counter (order), today's list, the gear, the cookie tray, Study with me's
 * video and settings (Shell/FocusOrder.swift, FocusRoom.swift, FocusStudyRoom.swift). */
import { useLiveQuery } from 'dexie-react-hooks'
import { useEffect, useState } from 'react'
import { addDays, format } from 'date-fns'
import { Check, ChevronLeft, ChevronRight, CirclePlus, ListVideo, Play, Heart, Coffee } from 'lucide-react'
import { db } from '../../db/db'
import type { FocusPrefs, FocusSession } from '../../db/types'
import { PaperButton, PaperGroup, PaperRow, PaperSegmented, PaperSheet, PaperToggle, openMenu } from '../../app/paper'
import { textDialog, toast } from '../../components/glass'
import { fromDateKey, toDateKey, cx } from '../../lib/util'
import { nativeFocusAction } from '../nativeShell/nativeFocus'
import { addStudyVideo } from '../study/library'
import { menuOf, nextGift, orderWords, shortMinutes, SIZES, SWEETNESS, TOPPINGS, type OrderRoom } from './logic'
import { baked, setRoom, useRoomPrefs } from './prefs'
import { drawCookie, drawTray, trayHeight } from './cookie'
import { drawCup } from './scenes'
import { Pic } from './Pic'
import { askNotify } from './device'

/* ---- the counter ---- */

export interface Order {
  noLimit: boolean
  focus: number
  rest: number
}

export function OrderSheet({ open, room, sessions, stamps, onClose, onOrder }: { open: boolean; room: OrderRoom | string; sessions: FocusSession[]; stamps: number; onClose: () => void; onOrder: (o: Order) => void }) {
  const kind = room === 'cookie' ? 'cookie' : 'cafe'
  const rp = useRoomPrefs()
  const [own, setOwn] = useState({ focus: 25, rest: 5 })
  const [size, setSize] = useState('0')
  const [pick, setPick] = useState('')
  useEffect(() => {
    if (!open) return
    void db.settings.get('settings').then((s) => {
      const f = s?.focus
      const mine = { focus: f?.focusMin ?? 25, rest: f?.shortBreakMin ?? 5 }
      setOwn(mine)
      const known = SIZES.findIndex((x) => x.focus === mine.focus && x.rest === mine.rest)
      setSize(useRoomPrefs.getState().noLimit ? '3' : String(known < 0 ? 4 : known))
    })
    setPick(kind === 'cookie' ? useRoomPrefs.getState().cookie : useRoomPrefs.getState().drink)
  }, [open, kind])
  const had: Record<string, number> = {}
  if (kind === 'cookie') for (const k of Object.values(baked())) had[k] = (had[k] ?? 0) + 1
  else for (const x of sessions) if (x.status === 'completed' && x.cafe?.drink) had[x.cafe.drink] = (had[x.cafe.drink] ?? 0) + 1
  const minutes = Number(size) < SIZES.length ? SIZES[Number(size)] : own
  const who = rp.name.trim()
  const ticket = `Order ${rp.orderNo + 1}  ·  ${orderWords(kind, pick, rp.sweet, rp.topping)}` + (who && kind === 'cafe' ? `  ·  for ${who}` : '')
  const choose = (id: string) => {
    setPick(id)
    setRoom(kind === 'cookie' ? { cookie: id } : { drink: id })
  }
  const gift = nextGift(stamps)
  const filled = stamps === 0 ? 0 : ((stamps - 1) % 10) + 1
  const stampWords = (stamps === 0 ? 'Finish a session to get your first stamp.' : `${stamps} stamp${stamps === 1 ? '' : 's'} so far.`) + (gift ? ` ${gift.name} in ${gift.more} more.` : '')
  return (
    <PaperSheet open={open} onClose={onClose} title={kind === 'cookie' ? 'What shall we bake?' : 'What can we get you?'} width={600} testid="focus-order-sheet">
      <div className="fr-menu">
        {menuOf(kind).map((x) => {
          const isOpen = stamps >= x.unlockAt
          const n = had[x.id] ?? 0
          const more = x.unlockAt - stamps
          const words = !isOpen ? `${more} more stamp${more === 1 ? '' : 's'}` : n > 0 ? `Had ${n}×` : x.note || 'New to you'
          return (
            <button key={x.id} type="button" disabled={!isOpen} aria-pressed={x.id === pick} aria-label={`${x.name}, ${words}`} className={cx('fr-item', x.id === pick && 'fr-on')} onClick={() => choose(x.id)} data-testid={`order-${x.id}`}>
              <Pic
                w={72}
                h={72}
                draw={(c) => {
                  if (kind === 'cookie') drawCookie(c, x.id, isOpen ? 1 : 0, 36, 72 * 0.48, 72 * 0.42, { squash: 0.8 })
                  else {
                    c.scale(72 / 440, 72 / 440)
                    drawCup(c, x.id, 1, '', 220, 390)
                  }
                }}
              />
              <b>{x.name}</b>
              <small>{words}</small>
            </button>
          )
        })}
      </div>
      <div className="fr-ask">
        <h3>Size, and how long you focus</h3>
        <PaperSegmented
          label="Size"
          value={size}
          onChange={setSize}
          options={[...SIZES.map((s, i) => ({ value: String(i), label: `${s.name} · ${s.focus} min` })), { value: '3', label: 'No limit' }, ...(size === '4' ? [{ value: '4', label: `Yours · ${own.focus} min` }] : [])]}
          className="fr-wide"
        />
      </div>
      {kind === 'cookie' ? (
        <div className="fr-ask">
          <h3>On top</h3>
          <PaperSegmented label="On top" value={String(rp.topping)} onChange={(v) => setRoom({ topping: Number(v) })} options={TOPPINGS.map((t, i) => ({ value: String(i), label: t }))} className="fr-wide" />
        </div>
      ) : (
        <>
          <div className="fr-ask">
            <h3>Sweetness</h3>
            <PaperSegmented label="Sweetness" value={String(rp.sweet)} onChange={(v) => setRoom({ sweet: Number(v) })} options={SWEETNESS.map((t, i) => ({ value: String(i), label: t }))} className="fr-wide" />
          </div>
          <div className="fr-ask">
            <h3>Name on the cup</h3>
            <input className="pp-field" placeholder="Your name" aria-label="Name on the cup" value={rp.name} onChange={(e) => setRoom({ name: e.target.value })} enterKeyHint="done" onKeyDown={(e) => e.key === 'Enter' && e.currentTarget.blur()} />
          </div>
        </>
      )}
      <div className="fr-stamps" role="group" aria-label={`Stamp card. ${stampWords}`}>
        <b>Stamp card</b>
        <div>
          {Array.from({ length: 10 }, (_, i) => (
            <span key={i} className={cx('fr-stamp', i < filled && 'fr-on')}>
              {i < filled && (kind === 'cookie' ? <Heart size={12} fill="currentColor" /> : <Coffee size={12} />)}
            </span>
          ))}
        </div>
        <small>{stampWords}</small>
      </div>
      <div className="fr-place">
        <p>{ticket}</p>
        <button
          type="button"
          className="fr-order"
          onClick={() => {
            if (kind === 'cafe') setRoom({ name: who })
            onClose()
            onOrder({ noLimit: size === '3', focus: minutes.focus, rest: minutes.rest })
          }}
          data-testid="order-place"
        >
          {size === '3' ? 'Order and start' : `Order and start  ·  ${minutes.focus} min`}
        </button>
      </div>
    </PaperSheet>
  )
}

/* ---- a day's sessions ---- */

export function TodaySheet({ open, onClose }: { open: boolean; onClose: () => void }) {
  const [day, setDay] = useState(toDateKey())
  useEffect(() => setDay(toDateKey()), [open])
  const rows = useLiveQuery(() => db.focusSessions.where('date').equals(day).toArray(), [day]) ?? []
  const tasks = useLiveQuery(() => db.tasks.toArray(), []) ?? []
  const list = rows.filter((x) => x.mode === 'focus').sort((a, b) => b.startedAt - a.startedAt)
  const isToday = day === toDateKey()
  const move = (d: number) => setDay(toDateKey(addDays(fromDateKey(day), d)))
  return (
    <PaperSheet open={open} onClose={onClose} title={isToday ? 'Today' : format(fromDateKey(day), 'EEE d MMM')} width={420} testid="focus-log">
      <div className="fr-days">
        <PaperButton square aria-label="The day before" icon={<ChevronLeft size={18} />} onClick={() => move(-1)} />
        <span>{list.length ? `${shortMinutes(list.reduce((a, x) => a + x.elapsedMs, 0))} of focus` : ''}</span>
        <PaperButton square aria-label="The day after" icon={<ChevronRight size={18} />} disabled={isToday} onClick={() => move(1)} />
      </div>
      <PaperGroup>
        {!list.length && <PaperRow label={<span className="fr-muted">{isToday ? 'No sessions yet today.' : 'No sessions on this day.'}</span>} />}
        {list.map((x) => {
          const early = x.status !== 'completed'
          const title = tasks.find((t) => t.id === x.taskId)?.title || x.note || x.subject || 'Focus'
          return (
            <PaperRow
              key={x.id}
              testid="session-row"
              label={
                <span className="fr-two">
                  <span>{title}</span>
                  <small>
                    {format(x.startedAt, 'HH:mm')}
                    {early ? ' · ended early' : ''}
                  </small>
                </span>
              }
              value={<b className={cx('fr-len', early && 'fr-muted')}>{shortMinutes(x.elapsedMs)}</b>}
            />
          )
        })}
      </PaperGroup>
    </PaperSheet>
  )
}

/* ---- the gear ---- */

const SWITCHES: { key: keyof FocusPrefs; title: string; on: boolean }[] = [
  { key: 'autoStartBreak', title: 'Start the break by itself', on: true },
  { key: 'autoStartNext', title: 'Start the next session by itself', on: false },
  { key: 'sound', title: 'Sound when a session ends', on: true },
  { key: 'notifications', title: 'Notification when a session ends', on: false },
  { key: 'keepAwake', title: 'Keep the screen on while it runs', on: true },
]

export function FocusSettingsSheet({ open, prefs, onClose }: { open: boolean; prefs: FocusPrefs; onClose: () => void }) {
  const full = useRoomPrefs((p) => p.full)
  const set = (patch: Partial<FocusPrefs>) => void nativeFocusAction({ action: 'prefs', patch })
  const picker = (el: HTMLElement, key: 'sessionsBeforeLong' | 'longBreakMin', options: number[], unit: string) =>
    openMenu(el, options.map((n) => ({ label: `${n} ${unit}`, checked: prefs[key] === n, onClick: () => set({ [key]: n }) })))
  return (
    <PaperSheet open={open} onClose={onClose} title="Focus settings" confirm={{ label: 'Done', onClick: onClose }} width={440} testid="focus-settings-sheet">
      <PaperGroup>
        {SWITCHES.map((s) => {
          const on = (prefs[s.key] as boolean | undefined) ?? s.on
          return (
            <PaperRow key={s.key} label={s.title} testid={`focus-setting-${s.key}`}>
              <PaperToggle
                on={on}
                label={s.title}
                onChange={async (v) => {
                  if (v && s.key === 'notifications' && !(await askNotify())) return toast('Notifications were not allowed. You can turn them on in your phone’s settings.', 'info')
                  set({ [s.key]: v })
                }}
              />
            </PaperRow>
          )
        })}
      </PaperGroup>
      <PaperGroup title="Long break">
        <PaperRow label="After" value={`${prefs.sessionsBeforeLong} sessions`} onClick={(el) => picker(el, 'sessionsBeforeLong', [2, 3, 4, 5, 6], 'sessions')} />
        <PaperRow label="Length" value={`${prefs.longBreakMin} min`} onClick={(el) => picker(el, 'longBreakMin', [10, 15, 20, 25, 30], 'min')} />
      </PaperGroup>
      <PaperGroup>
        <PaperRow
          label={
            <span className="fr-two">
              <span>Full-screen rooms</span>
              <small>On the Focus page</small>
            </span>
          }
        >
          <PaperToggle
            on={full}
            label="Full-screen rooms"
            onChange={(v) => {
              onClose()
              setRoom({ full: v })
            }}
          />
        </PaperRow>
      </PaperGroup>
    </PaperSheet>
  )
}

/* ---- today's tray ---- */

export function TraySheet({ open, sessions, onClose }: { open: boolean; sessions: FocusSession[]; onClose: () => void }) {
  const kinds = baked()
  const chosen = useRoomPrefs((p) => p.cookie)
  const cookies = [...sessions].reverse().map((x) => ({ kind: kinds[x.id] ?? chosen, done: x.status === 'completed' }))
  const n = cookies.filter((c) => c.done).length
  const width = Math.min(320, window.innerWidth - 48)
  const h = trayHeight(cookies.length, width)
  return (
    <PaperSheet open={open} onClose={onClose} title="Today's tray" width={360} testid="focus-tray-sheet">
      <p className="pp-hint">{!cookies.length ? 'Finish a session and its cookie lands here.' : n === cookies.length ? `${n} well done` : `${n} well done, ${cookies.length - n} stopped early`}</p>
      <div className="fr-center">
        <Pic w={width} h={h} draw={(c) => drawTray(c, cookies, width, h)} label={cookies.length ? `Today's tray: ${n} well done, ${cookies.length - n} stopped early` : "Today's tray, empty"} />
      </div>
    </PaperSheet>
  )
}

/* ---- Study with me ---- */

export function StudyVideoSheet({ open, onClose, onPlay }: { open: boolean; onClose: () => void; onPlay: (id: string, queue: string[]) => void }) {
  const videos = useLiveQuery(() => db.videos.toArray(), []) ?? []
  const playlists = (useLiveQuery(() => db.playlists.toArray(), []) ?? []).filter((p) => p.videoIds.length)
  const rp = useRoomPrefs()
  const mine = videos.find((v) => v.id === rp.video) ?? videos.find((v) => v.favorite) ?? videos[0]
  const pick = (video: string, playlist: string, queue: string[]) => {
    setRoom({ video, playlist })
    onPlay(video, queue)
    onClose()
  }
  const add = async () => {
    const url = await textDialog({ title: 'Add a video', body: 'Paste a YouTube link. It goes into your Study With Me library.', placeholder: 'YouTube link', confirmLabel: 'Add' })
    if (!url?.trim()) return
    const r = await addStudyVideo(url.trim())
    toast(r.message, r.id ? 'success' : 'error')
    if (r.id) setRoom({ video: r.id, playlist: '' })
  }
  return (
    <PaperSheet open={open} onClose={onClose} title="Your video" confirm={{ label: 'Done', onClick: onClose }} width={440} testid="study-room-videos">
      <PaperGroup>
        <PaperRow icon={<CirclePlus size={20} />} label="Add a YouTube link…" onClick={() => void add()} />
      </PaperGroup>
      {!!playlists.length && (
        <PaperGroup title="Playlists">
          {playlists.map((p) => (
            <PaperRow
              key={p.id}
              icon={<ListVideo size={20} />}
              label={
                <span className="fr-two">
                  <span>{p.name}</span>
                  <small>
                    {p.videoIds.length} video{p.videoIds.length === 1 ? '' : 's'}, one after another
                  </small>
                </span>
              }
              value={rp.playlist === p.id ? <Check size={18} /> : undefined}
              onClick={() => pick(p.videoIds[0], p.id, p.videoIds)}
            />
          ))}
        </PaperGroup>
      )}
      {!!videos.length && (
        <PaperGroup title="Videos">
          {videos.map((v) => (
            <PaperRow
              key={v.id}
              icon={v.videoId ? <img className="fr-thumb" src={`https://i.ytimg.com/vi/${v.videoId}/mqdefault.jpg`} alt="" /> : <Play size={20} />}
              label={
                <span className="fr-two">
                  <span>{v.title || 'Video'}</span>
                  <small>{v.channel}</small>
                </span>
              }
              value={!rp.playlist && mine?.id === v.id ? <Check size={18} /> : undefined}
              onClick={() => pick(v.id, '', videos.map((x) => x.id))}
            />
          ))}
        </PaperGroup>
      )}
    </PaperSheet>
  )
}

export function StudySettingsSheet({ open, onClose }: { open: boolean; onClose: () => void }) {
  const rp = useRoomPrefs()
  const rows = [
    { key: 'starts' as const, title: 'Start with the session', words: 'Start also plays the video' },
    { key: 'pauses' as const, title: 'Pause with the timer', words: 'Also on a break, and it plays again after' },
    { key: 'onStage' as const, title: 'Play on the big screen', words: 'Off: the small player you can move' },
  ]
  return (
    <PaperSheet open={open} onClose={onClose} title="Study with me" confirm={{ label: 'Done', onClick: onClose }} width={440} testid="study-room-settings">
      <PaperGroup>
        {rows.map((r) => (
          <PaperRow
            key={r.key}
            label={
              <span className="fr-two">
                <span>{r.title}</span>
                <small>{r.words}</small>
              </span>
            }
          >
            <PaperToggle on={rp[r.key]} label={r.title} onChange={(v) => setRoom({ [r.key]: v })} />
          </PaperRow>
        ))}
      </PaperGroup>
    </PaperSheet>
  )
}

/* ---- your own length, your own words ---- */

export function LengthSheet({ open, focusMin, breakMin, onClose, onSet }: { open: boolean; focusMin: number; breakMin: number; onClose: () => void; onSet: (f: number, b: number) => void }) {
  const [f, setF] = useState('')
  const [b, setB] = useState('')
  useEffect(() => {
    setF(String(focusMin))
    setB(String(breakMin))
  }, [open])
  const done = () => {
    onSet(Math.max(1, Math.min(180, Math.round(Number(f)) || focusMin)), Math.max(1, Math.min(120, Math.round(Number(b)) || breakMin)))
    onClose()
  }
  const field = (label: string, v: string, set: (s: string) => void, auto?: boolean) => (
    <label className="fr-ask">
      <h3>{label}</h3>
      <input className="pp-field" inputMode="numeric" value={v} onChange={(e) => set(e.target.value.replace(/\D/g, '').slice(0, 3))} onKeyDown={(e) => e.key === 'Enter' && done()} data-autofocus={auto || undefined} aria-label={label} />
    </label>
  )
  return (
    <PaperSheet open={open} onClose={onClose} title="Your own length" confirm={{ label: 'Set', onClick: done, testid: 'length-set' }} width={400}>
      <p className="pp-hint">Minutes of focus, then minutes of break.</p>
      {field('Focus minutes', f, setF, true)}
      {field('Break minutes', b, setB)}
    </PaperSheet>
  )
}

export function WorkSheet({ open, note, onClose, onSet }: { open: boolean; note: string; onClose: () => void; onSet: (v: string) => void }) {
  const [v, setV] = useState('')
  useEffect(() => setV(note), [open])
  const done = () => {
    onSet(v)
    onClose()
  }
  return (
    <PaperSheet open={open} onClose={onClose} title="What are you working on?" confirm={{ label: 'Set', onClick: done }} width={420}>
      <input className="pp-field" placeholder="Finish chapter 3 notes…" aria-label="What are you working on?" value={v} onChange={(e) => setV(e.target.value)} onKeyDown={(e) => e.key === 'Enter' && done()} data-autofocus />
    </PaperSheet>
  )
}

