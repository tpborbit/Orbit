/* The focus rooms as on the iPhone and iPad (Shell/FocusRoom.swift): one frame for the Timer, the Cookie oven, the
 * Café and Study with me. The rooms, the time, what you're working on, the length, the buttons and today's line are
 * always in the same places; another room changes only the picture. Full screen, the room fills the page behind them.
 * Every button goes through nativeFocusAction, the same as the iPad's. */
import { useLiveQuery } from 'dexie-react-hooks'
import { useEffect, useLayoutEffect, useMemo, useRef, useState, type ReactNode } from 'react'
import { createPortal } from 'react-dom'
import { useNavigate } from 'react-router-dom'
import { CheckCircle2, ChevronDown, ChevronRight, Circle, CircleDot, Coffee, Cookie, Folder, Leaf, Maximize2, Minimize2, Pencil, Settings, SlidersHorizontal, Archive, Volume2, VolumeX, X, ListVideo } from 'lucide-react'
import { db } from '../../db/db'
import type { FocusPrefs } from '../../db/types'
import { openMenu, type MenuItem, PaperHeader } from '../../app/paper'
import { confirmDialog } from '../../components/glass'
import { useSettings, useIsDark } from '../../stores/settings'
import { useFocus } from '../../stores/focus'
import { elapsed, remaining } from '../../lib/timer'
import { cx, toDateKey } from '../../lib/util'
import { nativeFocusAction, type NativeFocusCommand } from '../nativeShell/nativeFocus'
import { activeLayers, onAmbienceChange } from '../cafe/ambience'
import { bigRoomSvg, dayPart, ovenPlaces } from '../cafe/bigRooms'
import { StudyDialog } from '../cards/FlashcardsCard'
import { deckSummary } from '../cards/cards'
import { useStage } from '../study/stage'
import { setStudyFollows } from './follow'
import { newGift, orderWords, phaseOf, ROOMS, RING_COLOURS, shortMinutes, SOUNDS, streak, VOLUMES, isBreakPhase, type Phase, type Room } from './logic'
import { drawBig, drawCup, drawScene, screenRect, steam, tint, type Big, type Look, type Scene } from './scenes'
import { hx, parseColor, white } from './paint'
import { drawCookie } from './cookie'
import { keepCookies, setRoom, stampsOf, useRoomPrefs } from './prefs'
import { Pic, Steam } from './Pic'
import { OrderSheet, TodaySheet, FocusSettingsSheet, TraySheet, StudyVideoSheet, StudySettingsSheet, LengthSheet, WorkSheet } from './sheets'
import './focusRooms.css'

/** "No limit" sessions are planned as four hours (stores/focus.ts UNLIMITED_MS) */
const NO_LIMIT_MS = 4 * 60 * 60_000
export const clock = (ms: number) => {
  const s = Math.max(0, Math.ceil(ms / 1000))
  const h = Math.floor(s / 3600), m = Math.floor((s % 3600) / 60)
  const ss = String(s % 60).padStart(2, '0')
  return h > 0 ? `${h}:${String(m).padStart(2, '0')}:${ss}` : `${m}:${ss}`
}

/** the finish that was answered (Start break, One more), and your own words for the session, for One more */
let seen = ''
let words = ''

const send = (action: string, extra: Partial<NativeFocusCommand> = {}) => void nativeFocusAction({ action, ...extra })

function useSize<T extends HTMLElement>() {
  const ref = useRef<T>(null)
  const [size, setSize] = useState({ w: 0, h: 0 })
  useLayoutEffect(() => {
    const el = ref.current
    if (!el) return
    const on = () => setSize((s) => (s.w === el.clientWidth && s.h === el.clientHeight ? s : { w: el.clientWidth, h: el.clientHeight }))
    on()
    const o = new ResizeObserver(on)
    o.observe(el)
    return () => o.disconnect()
  }, [])
  return [ref, size] as const
}

function useWindowSize() {
  const [s, set] = useState({ w: window.innerWidth, h: window.innerHeight })
  useEffect(() => {
    const on = () => set({ w: window.innerWidth, h: window.innerHeight })
    window.addEventListener('resize', on)
    return () => window.removeEventListener('resize', on)
  }, [])
  return s
}

/** the phone's edges (the clock, the gesture bar) */
function useInsets() {
  const [v, set] = useState({ top: 0, bottom: 0 })
  useLayoutEffect(() => {
    const el = document.createElement('div')
    el.style.cssText = 'position:fixed;visibility:hidden;padding-top:env(safe-area-inset-top);padding-bottom:env(safe-area-inset-bottom)'
    document.body.appendChild(el)
    const read = () => {
      const c = getComputedStyle(el)
      set({ top: parseFloat(c.paddingTop) || 0, bottom: parseFloat(c.paddingBottom) || 0 })
    }
    read()
    window.addEventListener('resize', read)
    return () => {
      window.removeEventListener('resize', read)
      el.remove()
    }
  }, [])
  return v
}

/** the theme's own colours, for what is drawn on canvas */
function useLook(big: boolean): Look {
  const s = useSettings()
  const dark = useIsDark()
  const ring = useRoomPrefs((p) => p.ring)
  const [vars, setVars] = useState({ text: '#1d1d1f', bg: '#ffffff', accent: '#0a84ff' })
  useEffect(() => {
    // (after the theme has been put on the page)
    const t = setTimeout(() => {
      const c = getComputedStyle(document.documentElement)
      setVars({ text: c.getPropertyValue('--text'), bg: c.getPropertyValue('--bg'), accent: c.getPropertyValue('--accent') })
    }, 0)
    return () => clearTimeout(t)
  }, [s, dark])
  const own = RING_COLOURS.find((c) => c[0] === ring)
  // on a big room everything is light on dark glass, whatever the theme
  if (big) return { text: white(1), bg: white(0.1), dark: true, ring: own ? hx(own[1]) : white(1) }
  return { text: parseColor(vars.text, white(0.1)), bg: parseColor(vars.bg, white(1)), dark, ring: own ? hx(own[1]) : parseColor(vars.accent, hx(0x0a84ff)) }
}

function useThumb(videoId: string) {
  const [img, setImg] = useState<HTMLImageElement | null>(null)
  useEffect(() => {
    setImg(null)
    if (!videoId) return
    let alive = true
    const load = (names: string[]) => {
      const [name, ...rest] = names
      if (!name) return
      const i = new Image()
      // (YouTube answers a missing big picture with a tiny grey one)
      i.onload = () => alive && (i.naturalWidth > 120 || !rest.length ? setImg(i) : load(rest))
      i.onerror = () => alive && load(rest)
      i.src = `https://i.ytimg.com/vi/${videoId}/${name}.jpg`
    }
    load(['maxresdefault', 'mqdefault'])
    return () => {
      alive = false
    }
  }, [videoId])
  return img
}

type Sheet = null | 'order' | 'today' | 'settings' | 'tray' | 'videos' | 'study' | 'length' | 'work'

export function FocusRooms() {
  const f = useFocus()
  const t = f.timer
  const prefs = useSettings().focus
  const room = useRoomPrefs((p) => p.look)
  const rp = useRoomPrefs()
  const navigate = useNavigate()
  const win = useWindowSize()
  const inset = useInsets()
  const [sheet, setSheet] = useState<Sheet>(null)
  const fills = rp.full && win.h >= 640 && win.w >= 360
  const look = useLook(fills)

  const tasks = useLiveQuery(() => db.tasks.toArray(), []) ?? []
  const projects = useLiveQuery(() => db.projects.toArray(), []) ?? []
  const videos = useLiveQuery(() => db.videos.toArray(), []) ?? []
  const playlists = useLiveQuery(() => db.playlists.toArray(), []) ?? []
  const allSessions = useLiveQuery(() => db.focusSessions.toArray(), [])
  const today = toDateKey()
  const sessions = useMemo(() => allSessions ?? [], [allSessions])
  useEffect(() => keepCookies(sessions, today), [sessions, today])
  const todays = useMemo(() => sessions.filter((x) => x.date === today && x.mode === 'focus').sort((a, b) => b.startedAt - a.startedAt), [sessions, today])
  const stamps = stampsOf(sessions)

  const [sounds, setSounds] = useState<string[]>(() => activeLayers())
  useEffect(() => onAmbienceChange(() => setSounds(activeLayers())), [])
  // the notebook's "Café" button
  useEffect(() => {
    const go = () => setRoom({ look: 'cafe' })
    window.addEventListener('orbit:cafe', go)
    return () => window.removeEventListener('orbit:cafe', go)
  }, [])

  // ---- where the session is ----
  const status = t.status
  const spent = status === 'idle' ? 0 : elapsed(t, Math.max(f.now, Date.now()))
  const left = remaining(t, Math.max(f.now, Date.now()))
  const noLimitSession = t.mode === 'focus' && status !== 'idle' && t.plannedMs === NO_LIMIT_MS && prefs.focusMin !== 240
  const lastDone = todays.find((x) => x.status === 'completed')
  const phase: Phase = phaseOf({ status, mode: t.mode, elapsed: spent, lastDone, seen, now: Date.now() })
  if (t.mode === 'focus' && status !== 'idle') words = t.note ?? ''
  const progress = status === 'idle' ? 0 : noLimitSession ? Math.min(0.95, spent / (120 * 60_000)) : Math.min(1, spent / Math.max(1, t.plannedMs))
  const orders = room === 'cafe' || room === 'cookie'
  // a finished session shows without its clock running out first
  const [, again] = useState(0)

  const [sprinkles, setSprinkles] = useState(0)
  useEffect(() => {
    if (!isBreakPhase(phase) && phase !== 'finished') setSprinkles(0)
  }, [phase])

  // ---- the video of Study with me ----
  const video = videos.find((v) => v.id === rp.video) ?? videos.find((v) => v.favorite) ?? videos[0]
  const queue = playlists.find((p) => p.id === rp.playlist)?.videoIds ?? []
  const picture = useThumb(video?.videoId ?? '')
  const playing = useStage((s) => s.playing) && f.videoOpen

  const playVideo = () => {
    if (!video) return
    // the one already there carries on, another one opens
    const c = useStage.getState().control
    if (useFocus.getState().videoOpen && c) c('play')
    else send('video', { videoId: video.id, queue })
  }
  const toggleVideo = () => {
    if (!video) return setSheet('videos')
    const c = useStage.getState().control
    if (f.videoOpen && playing && c) c('pause')
    else playVideo()
  }

  const count = t.focusCount - (t.mode === 'focus' ? 0 : 1)
  const scene: Scene = {
    room,
    phase,
    progress: phase === 'ready' ? 0 : room === 'timer' ? progress : Math.round(progress * 400) / 400,
    cookie: rp.cookie,
    sprinkles: (phase === 'finished' || isBreakPhase(phase)) && rp.topping === 1 ? Math.max(0.75, sprinkles) : sprinkles,
    seed: count * 31 + 7,
    drink: rp.drink,
    name: rp.name.trim(),
    rain: sounds.includes('rain'),
    fire: sounds.includes('fire'),
    hour: new Date().getHours(),
    picture,
    playing: room === 'video' && playing,
  }

  // ---- calm: while it runs, only the picture, the time and what you're working on stay ----
  const [calm, setCalm] = useState(false)
  const hide = useRef(0)
  const stayAwake = (ms = 4500) => {
    clearTimeout(hide.current)
    if (phase !== 'running') return
    hide.current = window.setTimeout(() => {
      // a list is open: wait for it
      if (document.querySelector('.pp-scrim,[role="dialog"]')) stayAwake()
      else setCalm(true)
    }, ms)
  }
  useEffect(() => {
    setCalm(false)
    stayAwake()
    return () => clearTimeout(hide.current)
  }, [phase])
  const poke = () => {
    if (!calm) stayAwake(12_000)
  }

  // ---- the finish, the room's own way ----
  const was = useRef(phase)
  const [pop, setPop] = useState(0)
  useEffect(() => {
    if (phase === 'finished' && was.current === 'running') setPop((n) => n + 1)
    was.current = phase
  }, [phase])

  // ---- actions ----
  const answered = () => {
    if (lastDone) seen = lastDone.id
    again((n) => n + 1)
  }
  const place = () => {
    if (!orders) return
    const n = rp.orderNo + 1
    const ticket = `Order ${n}  ·  ${orderWords(room, room === 'cookie' ? rp.cookie : rp.drink, rp.sweet, rp.topping)}`
    setRoom(room === 'cafe' ? { orderNo: n, ticketCafe: ticket } : { orderNo: n, ticketCookie: ticket })
  }
  /** `patch`: the length an order brought */
  const start = (patch?: Partial<FocusPrefs>) => {
    const extra: Partial<NativeFocusCommand> = { mode: 'focus', noLimit: useRoomPrefs.getState().noLimit }
    if (patch) extra.patch = patch
    place()
    if (room === 'video' && rp.starts) playVideo()
    if (room === 'cafe') {
      extra.drink = useRoomPrefs.getState().drink as NativeFocusCommand['drink']
      extra.name = useRoomPrefs.getState().name
    }
    if (phase === 'finished' && !t.taskId && words) extra.note = words
    answered()
    setStudyFollows(room === 'video')
    send('start', extra)
  }
  const main = () => {
    stayAwake()
    if (phase === 'ready') start()
    else if (phase === 'running' || phase === 'onBreak') send('pause')
    else if (phase === 'paused' || phase === 'breakPaused') {
      send('resume')
      // a session begun in another room: the video joins in here too
      if (phase === 'paused' && room === 'video' && rp.starts) {
        setStudyFollows(true)
        playVideo()
      }
    } else {
      const begun = status === 'running'
      answered()
      if (!begun) send('start', { mode: 'break' })
    }
  }
  const second = async () => {
    if (phase === 'finished') return start()
    if (phase === 'onBreak' || phase === 'breakPaused') {
      answered()
      return send('mode', { mode: 'focus' })
    }
    // End: a session without a limit is done when you say so; ending early asks once, after the first minute
    if (noLimitSession && spent > 60_000) return send('finish')
    if (spent > 60_000 && !(await confirmDialog({ title: 'End this session?', body: `The ${shortMinutes(spent)} so far are kept.`, confirmLabel: 'End', danger: true }))) return
    send('reset')
  }
  const pickRoom = (r: Room) => {
    setRoom({ look: r })
    setCalm(false)
    stayAwake()
  }
  const setLength = (focusMin: number, shortBreakMin: number) => {
    setRoom({ noLimit: false })
    send('prefs', { patch: { focusMin, shortBreakMin } })
  }
  const fill = (full: boolean) => setRoom({ full })
  const leave = () => ((window.history.state as { idx?: number } | null)?.idx ? navigate(-1) : navigate('/'))

  // ---- words ----
  const taskTitle = tasks.find((x) => x.id === t.taskId)?.title ?? ''
  const lastTitle = lastDone ? (tasks.find((x) => x.id === lastDone.taskId)?.title ?? lastDone.note ?? lastDone.subject ?? '') : ''
  const workTitle = taskTitle || t.note || (phase === 'finished' ? lastTitle : '') || projects.find((p) => p.id === t.projectId)?.name || ''

  const workMenu = (el: HTMLElement) => {
    const open = tasks.filter((x) => x.status !== 'done' && (x.id === t.taskId || !x.dueDate || x.dueDate <= today)).slice(0, 12)
    const items: MenuItem[] = [
      { label: 'Nothing in particular', checked: !workTitle, onClick: () => send('link', { taskId: '' }) },
      { label: 'In your own words…', icon: <Pencil size={17} />, onClick: () => setSheet('work') },
      ...open.map((x, i): MenuItem => ({ label: x.title, checked: x.id === t.taskId, separator: i === 0, onClick: () => send('link', { taskId: x.id }) })),
    ]
    if (projects.length)
      items.push({
        label: 'Project',
        icon: <Folder size={17} />,
        separator: true,
        items: [{ label: 'No project', checked: !t.projectId, onClick: () => send('link', { projectId: '' }) }, ...projects.slice(0, 20).map((p): MenuItem => ({ label: p.name, checked: p.id === t.projectId, onClick: () => send('link', { projectId: p.id }) }))],
      })
    openMenu(el, items)
  }
  const brk = prefs.shortBreakMin
  const lengthMenu = (el: HTMLElement) => {
    const preset = (x: number, y: number): MenuItem => ({ label: `${x} min  ·  ${y} min break`, checked: !rp.noLimit && prefs.focusMin === x && brk === y, onClick: () => setLength(x, y), testid: `preset-${x}` })
    const known = (prefs.focusMin === 25 && brk === 5) || (prefs.focusMin === 50 && brk === 10)
    openMenu(el, [
      preset(25, 5),
      preset(50, 10),
      { label: known ? 'Your own…' : `${prefs.focusMin} min, your own…`, checked: !known && !rp.noLimit, onClick: () => setSheet('length'), testid: 'preset-own' },
      { label: 'No limit', checked: rp.noLimit, onClick: () => setRoom({ noLimit: true }) },
      { label: 'Take a break now', icon: <Leaf size={17} />, separator: true, onClick: () => (answered(), send('start', { mode: 'break' })) },
    ])
  }
  const colourMenu = (el: HTMLElement) => {
    const dot = (c: string) => <span className="fr-dot" style={{ background: c }} />
    openMenu(
      el,
      [
        { label: 'Theme colour', icon: dot('var(--accent)'), checked: !rp.ring, onClick: () => setRoom({ ring: '' }) },
        ...RING_COLOURS.map(([name, v]): MenuItem => ({ label: name, icon: dot('#' + v.toString(16).padStart(6, '0')), checked: rp.ring === name, onClick: () => setRoom({ ring: name }) })),
      ],
      'Ring colour',
    )
  }
  const soundMenu = (el: HTMLElement) => {
    openMenu(
      el,
      [
        ...SOUNDS.map((s): MenuItem => ({ label: s.name, checked: sounds.includes(s.id), onClick: () => send('ambience', { k: s.id, vol: sounds.includes(s.id) ? 0 : rp.volume }) })),
        {
          label: 'Volume',
          icon: <Volume2 size={17} />,
          separator: true,
          items: VOLUMES.map(([label, v]): MenuItem => ({ label, checked: Math.abs(rp.volume - v) < 0.18, onClick: () => (setRoom({ volume: v }), activeLayers().forEach((k) => send('ambience', { k, vol: v }))) })),
        },
      ],
      'Café sounds',
    )
  }

  const cards = useLiveQuery(() => db.cards.toArray(), []) ?? []
  const decks = deckSummary(cards)
  const due = decks.reduce((n, d) => n + d.due, 0)
  const [studying, setStudying] = useState('')
  let line = ''
  let lineTap: ((el: HTMLElement) => void) | null = null
  if (phase === 'ready') {
    line = rp.noLimit ? 'No limit' : `${prefs.focusMin} min  ·  ${brk} min break`
    lineTap = lengthMenu
  } else if (phase === 'running') line = orders ? (room === 'cafe' ? rp.ticketCafe : rp.ticketCookie) : room === 'video' ? (video?.title ?? '') : ''
  else if (phase === 'paused' || phase === 'breakPaused') line = 'Paused'
  else if (phase === 'finished') {
    const did = shortMinutes(Math.max(60_000, lastDone?.elapsedMs ?? 0))
    const breakMin = t.mode === 'long_break' ? prefs.longBreakMin : prefs.shortBreakMin
    line = status === 'running' ? `${did}  ·  your break has started, ${clock(left)}` : `${did}  ·  a ${breakMin} min break is next`
    const gift = orders ? newGift(stamps) : null
    if (gift) line = `New on the menu: ${gift}`
  } else {
    line = due ? `${due} flashcard${due === 1 ? '' : 's'} due: a quick review?` : 'Look up, stretch, drink some water'
    if (due) lineTap = () => setStudying(decks.find((d) => d.due > 0)!.deck)
  }
  const [first, other] = phase === 'ready' ? ['Start', ''] : phase === 'running' ? ['Pause', 'End'] : phase === 'paused' ? ['Resume', 'End'] : phase === 'finished' ? ['Start break', 'One more'] : phase === 'onBreak' ? ['Pause', 'Skip break'] : ['Resume', 'Skip break']

  const ms = todays.reduce((a, x) => a + x.elapsedMs, 0)
  const n = todays.length
  const days = streak(sessions)
  const todayLine = (n === 0 ? 'No sessions yet today' : `${shortMinutes(ms)} today  ·  ${n} session${n === 1 ? '' : 's'}`) + (days > 1 ? `  ·  ${days} days in a row` : '')

  // ---- the pieces ----
  const tapScene = () => {
    if (room === 'video' && !calm) return toggleVideo()
    if (phase === 'ready') return orders ? setSheet('order') : room === 'video' ? setSheet('videos') : undefined
    if (isBreakPhase(phase) && room === 'cookie') return setSprinkles((s) => Math.min(1, s + 0.25))
    if (phase !== 'running') return
    if (calm) {
      setCalm(false)
      stayAwake()
    } else setCalm(true)
  }
  const sceneWords = (() => {
    if (room === 'timer') return phase === 'finished' ? 'Timer, the ring is complete' : `Timer, ${Math.floor(progress * 100)} percent done`
    if (room === 'cookie') {
      if (phase === 'finished') return 'Your cookie is out of the oven'
      if (isBreakPhase(phase)) return sprinkles > 0 ? 'Your cookie, decorated' : 'Your cookie is cooling. Tap to decorate it'
      return 'Cookie oven: ' + (progress > 0.75 ? 'turning well done' : progress > 0.4 ? 'golden edges' : progress > 0.05 ? 'spreading' : 'raw dough')
    }
    if (room === 'video') return 'Study with me: ' + (video?.title ?? 'no video yet')
    return `Café: ${orderWords('cafe', rp.drink, rp.sweet, 0).split(',')[0]}, ${phase === 'finished' || isBreakPhase(phase) ? 'finished' : `${Math.floor((1 - progress) * 100)} percent left`}`
  })()

  const time = phase === 'finished' ? 'Nicely done' : clock(phase === 'ready' ? (rp.noLimit ? 0 : prefs.focusMin * 60_000) : noLimitSession ? Math.floor(spent / 1000) * 1000 : left)
  const workOpen = phase === 'ready' || (phase === 'finished' && !!taskTitle)
  const [ticked, setTicked] = useState('')
  const taskDone = !!ticked && ticked === t.taskId + phase

  const timeEl = (
    <div className={cx('fr-time', phase === 'finished' && 'fr-done-words')} data-testid="timer-display" role="timer">
      {time}
    </div>
  )
  const workEl = (
    <button
      type="button"
      className={cx('fr-work', !workTitle && phase === 'ready' && 'fr-faint')}
      disabled={!workOpen}
      data-testid="focus-work"
      onClick={(e) => {
        if (phase === 'ready') return workMenu(e.currentTarget)
        if (t.taskId && !taskDone) {
          send('task-done', { id: t.taskId })
          setTicked(t.taskId + phase)
        }
      }}
    >
      {isBreakPhase(phase) ? (
        <span>{t.mode === 'long_break' ? 'Long break' : 'Break'}</span>
      ) : phase === 'finished' ? (
        <>
          {taskTitle && (taskDone ? <CheckCircle2 size={18} /> : <Circle size={18} />)}
          <span>{taskTitle || workTitle}</span>
        </>
      ) : (
        <>
          <span>{workTitle || (phase === 'ready' ? 'What are you working on?' : 'Focus')}</span>
          {phase === 'ready' && <ChevronDown size={15} />}
        </>
      )}
    </button>
  )
  const lineEl = (
    <button type="button" className="fr-line" disabled={!lineTap} onClick={(e) => lineTap?.(e.currentTarget)} data-testid="focus-line">
      <span>{line}</span>
      {lineTap && (phase === 'ready' ? <ChevronDown size={14} /> : <ChevronRight size={14} />)}
    </button>
  )
  const buttons = (
    <div className="fr-buttons">
      <button type="button" className="fr-main" onClick={main} data-testid={phase === 'ready' ? 'start' : first === 'Pause' ? 'pause' : first === 'Resume' ? 'resume' : 'focus-main'}>
        {first}
      </button>
      {other && (
        <button type="button" className="fr-second" onClick={() => void second()} data-testid="focus-second">
          {other}
        </button>
      )}
    </div>
  )
  const todayEl = (
    <button type="button" className="fr-today" onClick={() => setSheet('today')} data-testid="focus-today-line">
      {todayLine}
    </button>
  )

  const corner = (icon: ReactNode, label: string, words: string, onClick: (el: HTMLElement) => void, testid: string) => (
    <button type="button" className="fr-corner" aria-label={words} onClick={(e) => (poke(), onClick(e.currentTarget))} data-testid={testid}>
      <span className="fr-disc">{icon}</span>
      <span className="fr-corner-name">{label}</span>
    </button>
  )
  const orderPic = orders ? (
    <Pic
      w={32}
      h={32}
      draw={(c) => {
        if (room === 'cookie') drawCookie(c, rp.cookie, 1, 16, 32 * 0.48, 32 * 0.42, { squash: 0.8 })
        else {
          c.scale(32 / 440, 32 / 440)
          drawCup(c, rp.drink, 1, '', 220, 390)
        }
      }}
    />
  ) : null
  const corners: [ReactNode, ReactNode] =
    room === 'timer'
      ? [corner(<CircleDot size={19} />, 'Colour', 'Ring colour', colourMenu, 'focus-colour'), null]
      : room === 'cookie'
        ? [corner(orderPic ?? <Cookie size={19} />, 'Order', 'Order a cookie', () => setSheet('order'), 'focus-order'), corner(<Archive size={19} />, todays.length ? `Tray · ${todays.length}` : 'Tray', `Today's tray, ${todays.length} cookie${todays.length === 1 ? '' : 's'}`, () => setSheet('tray'), 'focus-tray')]
        : room === 'cafe'
          ? [corner(orderPic ?? <Coffee size={19} />, 'Order', 'Order a drink', () => setSheet('order'), 'focus-order'), corner(sounds.length ? <Volume2 size={19} /> : <VolumeX size={19} />, 'Sound', 'Café sounds', soundMenu, 'focus-sound')]
          : [corner(<ListVideo size={19} />, 'Video', 'Choose the video', () => setSheet('videos'), 'focus-video'), corner(<SlidersHorizontal size={19} />, 'Settings', 'Study with me settings', () => setSheet('study'), 'focus-study-settings')]

  const tiles = (
    <div className="fr-rooms" role="radiogroup" aria-label="Rooms">
      {ROOMS.map((r) => (
        <button key={r.id} type="button" role="radio" aria-checked={r.id === room} className={cx('fr-tile', r.id === room && 'fr-on')} onClick={() => pickRoom(r.id)} data-testid={`room-${r.id}`}>
          <span className="fr-tile-ring">
            <Pic w={48} h={48} draw={(c) => drawScene(c, { ...scene, room: r.id, phase: 'running', progress: r.id === 'cookie' ? 0.6 : 0.3, sprinkles: 0, name: '', playing: false }, look, 0, 0, 48)} />
          </span>
          <span className="fr-tile-name">{r.name}</span>
        </button>
      ))}
    </div>
  )

  const sheets = (
    <>
      <OrderSheet open={sheet === 'order'} room={orders ? room : 'cafe'} sessions={sessions} stamps={stamps} onClose={() => setSheet(null)} onOrder={(o) => {
        setRoom({ noLimit: o.noLimit })
        // in the middle of a session: the new one is for the next time
        if (phase === 'ready') start({ focusMin: o.focus, shortBreakMin: o.rest })
        else send('prefs', { patch: { focusMin: o.focus, shortBreakMin: o.rest } })
      }} />
      <TodaySheet open={sheet === 'today'} onClose={() => setSheet(null)} />
      <FocusSettingsSheet open={sheet === 'settings'} prefs={prefs} onClose={() => setSheet(null)} />
      <TraySheet open={sheet === 'tray'} sessions={todays} onClose={() => setSheet(null)} />
      <StudyVideoSheet open={sheet === 'videos'} onClose={() => setSheet(null)} onPlay={(id, q) => {
        // while it runs (or something is already playing) the choice plays at once
        if (phase === 'running' || f.videoOpen) send('video', { videoId: id, queue: q })
      }} />
      <StudySettingsSheet open={sheet === 'study'} onClose={() => setSheet(null)} />
      <LengthSheet open={sheet === 'length'} focusMin={prefs.focusMin} breakMin={brk} onClose={() => setSheet(null)} onSet={setLength} />
      <WorkSheet open={sheet === 'work'} note={t.note ?? ''} onClose={() => setSheet(null)} onSet={(v) => send('link', { note: v })} />
    </>
  )

  const fillButton = (
    <button type="button" className={fills ? 'fr-round' : 'fr-plain'} aria-label={fills ? 'Show the tabs' : 'Full screen'} onClick={() => fill(!fills)} data-testid="focus-full">
      {fills ? <Minimize2 size={18} /> : <Maximize2 size={18} />}
    </button>
  )
  const gear = (
    <button type="button" className={fills ? 'fr-round' : 'fr-plain'} aria-label="Focus settings" onClick={() => setSheet('settings')} data-testid="focus-settings">
      <Settings size={19} />
    </button>
  )

  return (
    <>
      {fills ? (
        <Full
          win={win}
          inset={inset}
          room={room}
          scene={scene}
          look={look}
          calm={calm}
          pop={pop}
          rain={scene.rain}
          words={sceneWords}
          onScene={tapScene}
          onTouch={poke}
          stage={room === 'video' && rp.onStage}
          header={
            <>
              <button type="button" className="fr-round" aria-label="Leave Focus" onClick={leave} data-testid="focus-leave">
                <X size={20} />
              </button>
              <span className="fr-grow" />
              {fillButton}
              {gear}
            </>
          }
          tiles={tiles}
          corners={corners}
          time={timeEl}
          work={workEl}
          line={lineEl}
          buttons={buttons}
          today={todayEl}
        />
      ) : (
        <Windowed scene={scene} look={look} pop={pop} words={sceneWords} onScene={tapScene} onTouch={poke} calm={calm} stage={room === 'video' && rp.onStage} header={<PaperHeader title="Focus" actions={<>{win.h >= 640 && win.w >= 360 && fillButton}{gear}</>} />} tiles={tiles} corners={corners} time={timeEl} work={workEl} line={lineEl} buttons={buttons} today={todayEl} />
      )}
      {studying && <StudyDialog deck={studying} cards={cards} onClose={() => setStudying('')} />}
      {sheets}
    </>
  )
}

interface Parts {
  scene: Scene
  look: Look
  calm: boolean
  pop: number
  words: string
  stage: boolean
  onScene: () => void
  onTouch: () => void
  header: ReactNode
  tiles: ReactNode
  corners: [ReactNode, ReactNode]
  time: ReactNode
  work: ReactNode
  line: ReactNode
  buttons: ReactNode
  today: ReactNode
}

/** the study's screen is where the player goes while you're in that room */
function useStageRect(ref: React.RefObject<HTMLElement | null>, on: boolean, r: { x: number; y: number; w: number; h: number }) {
  useEffect(() => {
    const el = ref.current
    if (!on || !el) return
    const put = () => {
      const b = el.getBoundingClientRect()
      useStage.setState({ rect: { x: b.left + r.x, y: b.top + r.y, w: r.w, h: r.h } })
    }
    put()
    window.addEventListener('scroll', put, true)
    window.addEventListener('resize', put)
    return () => {
      window.removeEventListener('scroll', put, true)
      window.removeEventListener('resize', put)
      useStage.setState({ rect: null })
    }
  }, [on, r.x, r.y, r.w, r.h])
}

/** full screen: the room behind everything, the rooms at the top, the rest in one panel at the bottom */
function Full(p: Parts & { win: { w: number; h: number }; inset: { top: number; bottom: number }; room: Room; rain: boolean }) {
  const { w, h } = p.win
  const top = p.inset.top + 10
  const ry = w >= 640 ? top : top + 52
  const pw = Math.min(600, w - 24), ph = 258
  const px = w / 2 - pw / 2
  const py = h - Math.max(p.inset.bottom, 8) - 10 - ph
  const base = Math.round(py - 30)
  const u = Math.min(w, h) / 1000
  const from = ry + 94 + 12
  const mw = Math.min(w - 12, Math.max(760 * u, 560))
  const mh = base - from + 26
  const mx = w / 2 - mw / 2
  const foot = base - from
  const oven = ovenPlaces(w, h, base, u).win
  const g: Big = { w: mw, foot, page: { w, h }, oven }
  const part = dayPart(p.scene.hour)
  const room = p.room === 'video' ? 'study' : p.room
  const backdrop = useMemo(() => 'data:image/svg+xml;charset=utf-8,' + encodeURIComponent(bigRoomSvg({ room, w, h, base, part, rain: p.rain })), [room, w, h, base, part, p.rain])
  const ref = useRef<HTMLDivElement>(null)
  const screen = screenRect(mw, foot)
  useStageRect(ref, p.stage, screen)
  const st = steam(p.scene, g, 0)
  const side = pw < 420 ? 84 : 112
  // (over the app's bars too)
  return createPortal(
    <div className={cx('fr-full', p.calm && 'fr-calm')} style={{ background: tint(p.room, p.scene.hour) }} data-testid="focus-rooms" onPointerDown={p.onTouch}>
      <img className="fr-backdrop" src={backdrop} alt="" draggable={false} />
      <div ref={ref} key={p.pop} className={cx('fr-scene', p.pop > 0 && 'fr-pop')} style={{ left: mx, top: from, width: mw, height: mh }} onClick={p.onScene} data-testid="focus-scene">
        <Pic w={mw} h={mh} label={p.words} draw={(c) => drawBig(c, p.scene, p.look, g)} />
        {st && <Steam at={st} w={mw} h={mh} />}
      </div>
      {p.calm && <button type="button" className="fr-wake" aria-label="Show the buttons" onClick={p.onScene} />}
      <div className="fr-head fr-hides" style={{ top }}>
        {p.header}
      </div>
      <div className="fr-rooms-back fr-hides" style={{ top: ry, left: w / 2 - (Math.min(348, w - 40) + 20) / 2, width: Math.min(348, w - 40) + 20 }}>
        {p.tiles}
      </div>
      <div className="fr-panel-back fr-hides" style={{ left: px, top: py, width: pw, height: ph }} />
      <div className="fr-panel" style={{ left: px, top: py, width: pw, height: ph }}>
        <div className="fr-panel-time">
          <div className="fr-side fr-hides" style={{ width: side }}>{p.corners[0]}</div>
          {p.time}
          <div className="fr-side fr-hides" style={{ width: side }}>{p.corners[1]}</div>
        </div>
        {p.work}
        <div className="fr-hides">{p.line}</div>
        <div className="fr-hides fr-buttons-row">{p.buttons}</div>
        <div className="fr-hides">{p.today}</div>
      </div>
    </div>,
    document.body,
  )
}

/** with the tabs: a page like the others, the room in its round window */
function Windowed(p: Parts) {
  const [ref, size] = useSize<HTMLDivElement>()
  const [screen, setSceneSize] = useState({ h: window.innerHeight })
  useEffect(() => {
    const on = () => setSceneSize({ h: window.innerHeight })
    window.addEventListener('resize', on)
    return () => window.removeEventListener('resize', on)
  }, [])
  const short = size.w >= 640 && screen.h < 860
  const d = Math.max(150, Math.min(560, size.w - 110, screen.h - (short ? 500 : 560)))
  const box = useRef<HTMLDivElement>(null)
  const s = d / 1000
  useStageRect(box, p.stage, { x: 170 * s, y: 270 * s, w: 660 * s, h: 371 * s })
  const st = steam(p.scene, null, d)
  return (
    <div className="fr-page" ref={ref} data-testid="focus-rooms" onPointerDown={p.onTouch}>
      <div className={cx('fr-col', p.calm && 'fr-calm')}>
        <div className="fr-hides fr-page-head">{p.header}</div>
        <div className="fr-hides">{p.tiles}</div>
        <div className="fr-window" style={{ width: d + 64 }}>
          <div ref={box} key={p.pop} className={cx('fr-scene-window', p.pop > 0 && 'fr-pop')} style={{ width: d, height: d }} onClick={p.onScene} data-testid="focus-scene">
            <Pic w={d} h={d} label={p.words} draw={(c) => drawScene(c, p.scene, p.look, 0, 0, d)} />
            {st && <Steam at={st} w={d} h={d} />}
          </div>
          <div className="fr-left fr-hides">{p.corners[0]}</div>
          <div className="fr-right fr-hides">{p.corners[1]}</div>
        </div>
        {p.time}
        {p.work}
        <div className="fr-hides">{p.line}</div>
        <div className="fr-hides fr-buttons-row">{p.buttons}</div>
        <div className="fr-grow" />
        <div className="fr-hides">{p.today}</div>
      </div>
    </div>
  )
}

