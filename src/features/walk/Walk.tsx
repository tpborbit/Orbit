/* The walkthrough over the web pages (ShellWalk.swift): the page goes dark, the button that matters lights up, a card
 * explains, and you tap the real button or Next. Also the offer to someone new, and the list of tours. */
import { useEffect, useLayoutEffect, useRef, useState } from 'react'
import { createPortal } from 'react-dom'
import { useLocation } from 'react-router-dom'
import { Check, Hand, X } from 'lucide-react'
import { PaperSheet, pushBack } from '../../app/paper'
import { db } from '../../db/db'
import { isAndroidApp, OrbitNative } from '../../native'
import { useNativeEditorOpen } from '../nativeEditor/openState'
import { hasNotebookTours, startNotebookTour } from './bridge'
import { bring, mostlyAway, visible, type Rect } from './find'
import { count, editorOpen, PAGE_TOURS, type WalkStep } from './steps'
import { isFresh, markOffered, markSeen, offered, seen, setFresh, startWalk, stopWalk, useWalk } from './store'
import { stepWords, tourInfo, ui, WORDS } from './text'
import './walk.css'

const TICK = 120

/** one tour, from its first step to its last */
function Runner({ tour }: { tour: string }) {
  const [steps] = useState<WalkStep[]>(() => PAGE_TOURS[tour]())
  const [view, setView] = useState<{ index: number; hole: Rect | null; nice: boolean }>({ index: -1, hole: null, nice: false })
  const me = useRef({ index: -1, since: 0, fetched: 0, nice: 0, native: false })
  const native = useNativeEditorOpen((s) => s.open)

  const end = () => {
    markSeen(tour)
    stopWalk()
  }
  const goTo = (from: number) => {
    let i = from
    while (i < steps.length && steps[i].skip?.()) i++
    if (i >= steps.length) return end()
    const m = me.current
    Object.assign(m, { index: i, since: Date.now(), nice: 0 })
    useWalk.setState({ step: steps[i].id })
    steps[i].before?.()
    setView({ index: i, hole: null, nice: false })
  }
  const tick = () => {
    const m = me.current
    const s = steps[m.index]
    if (!s) return
    // the Android editor is over the page, with its own card: wait for it to close
    if (useNativeEditorOpen.getState().open) {
      if (s.id === 'create' || s.id === 'write') {
        m.native = true
        useWalk.setState({ step: s.id })
      }
      return
    }
    if (m.native) {
      m.native = false
      return goTo(steps.findIndex((x) => x.id === 'tab-today'))
    }
    void count()
    if (m.nice) {
      if (Date.now() - m.nice > 550) goTo(m.index + 1)
      return
    }
    if (s.done?.()) {
      m.nice = Date.now()
      return setView((v) => ({ ...v, nice: true }))
    }
    const el = s.find?.() ?? null
    let r = el ? visible(el) : null
    if (el && mostlyAway(el, r) && Date.now() - m.fetched > 800) {
      m.fetched = Date.now()
      bring(el)
    }
    if (r && s.roomBelow) r = { ...r, h: Math.max(140, Math.min(r.h, window.innerHeight - r.y - 260)) }
    if (r) m.since = Date.now()
    // it isn't on this screen (a narrow window, nothing there yet): on without it, quietly
    else if (!s.plain && Date.now() - m.since > (s.patient ? 8000 : 1800)) return goTo(m.index + 1)
    setView((v) => (same(v.hole, r) && v.index === m.index ? v : { index: m.index, hole: r, nice: false }))
  }

  const latest = useRef(tick)
  latest.current = tick
  useEffect(() => {
    void count().then(() => goTo(0))
    const t = setInterval(() => latest.current(), TICK)
    // Back leaves the tour (a sheet or menu opened since then closes first)
    const off = pushBack(end)
    return () => {
      clearInterval(t)
      off()
    }
  }, [])

  const s = steps[view.index]
  if (!s || (native && editorOpen())) return null
  const next = () => {
    if (me.current.nice) return
    if (s.done && !s.done()) {
      s.act?.()
      if (s.waits) return
    }
    goTo(view.index + 1)
  }
  const words = stepWords(s.id)
  const first = view.index === 0
  const last = view.index === steps.length - 1
  return createPortal(
    <div data-walk data-testid="walk" data-step={s.id}>
      <Light hole={view.hole} plain={!!s.plain} free={!!s.done} />
      {(s.plain || view.hole) && (
        <Card hole={s.plain ? null : view.hole} plain={!!s.plain} low={!!s.low}>
          <div className="wk-bar" role="progressbar" aria-valuemin={1} aria-valuemax={steps.length} aria-valuenow={view.index + 1}>
            <i style={{ width: `${((view.index + 1) / steps.length) * 100}%` }} />
          </div>
          <h2>{words.title}</h2>
          <p>
            <Bold text={words.body} />
          </p>
          <div className="wk-row">
            {!last && (
              <button type="button" className="wk-skip" onClick={end} data-testid="walk-skip">
                {s.plain && first ? ui('notNow') : ui('skip')}
              </button>
            )}
            <span className="wk-gap" />
            {view.nice ? (
              <span className="wk-nice">
                <Check size={16} strokeWidth={3} /> {ui('nice')}
              </span>
            ) : (
              s.done && (
                <span className="wk-turn">
                  <Hand size={15} /> {ui('yourTurn')}
                </span>
              )
            )}
            <button type="button" className={s.done ? 'wk-next wk-quiet' : 'wk-next'} onClick={next} data-testid="walk-next">
              {s.next === 'start' ? ui('start') : s.next === 'done' || last ? ui('done') : ui('next')}
            </button>
          </div>
        </Card>
      )}
    </div>,
    document.body,
  )
}

const same = (a: Rect | null, b: Rect | null) => a === b || (!!a && !!b && Math.abs(a.x - b.x) < 1 && Math.abs(a.y - b.y) < 1 && Math.abs(a.w - b.w) < 1 && Math.abs(a.h - b.h) < 1)

function grown(h: Rect): Rect {
  const x = Math.max(3, h.x - 7)
  const y = Math.max(3, h.y - 6)
  return { x, y, w: Math.min(window.innerWidth - 3, h.x + h.w + 7) - x, h: Math.min(window.innerHeight - 3, h.y + h.h + 6) - y }
}

/** the dark with the light cut out of it. Nothing lit: the page is free to use, so nobody is ever stuck behind it */
function Light({ hole, plain, free }: { hole: Rect | null; plain: boolean; free: boolean }) {
  const stop = (e: React.SyntheticEvent) => (e.preventDefault(), e.stopPropagation())
  if (plain) return <div className="wk-block wk-dim" onPointerDown={stop} />
  if (!hole) return null
  const h = grown(hole)
  const block = (style: React.CSSProperties) => <div className="wk-block" style={style} onPointerDown={stop} />
  return (
    <>
      <div className="wk-light" style={{ left: h.x, top: h.y, width: h.w, height: h.h, borderRadius: Math.min(16, h.h / 2) }} data-testid="walk-light" />
      {block({ left: 0, top: 0, right: 0, height: h.y })}
      {block({ left: 0, top: h.y + h.h, right: 0, bottom: 0 })}
      {block({ left: 0, top: h.y, width: h.x, height: h.h })}
      {block({ left: h.x + h.w, top: h.y, right: 0, height: h.h })}
      {/* something to read: only the card answers */}
      {!free && block({ left: h.x, top: h.y, width: h.w, height: h.h })}
    </>
  )
}

/** beside the light, never over it when there's room (and above the keyboard) */
function Card({ hole, plain, low, children }: { hole: Rect | null; plain: boolean; low: boolean; children: React.ReactNode }) {
  const ref = useRef<HTMLDivElement>(null)
  const [pos, setPos] = useState<{ left: number; top: number } | null>(null)
  useLayoutEffect(() => {
    const el = ref.current
    if (!el) return
    const vv = window.visualViewport
    const safe = { x: 14, y: (vv?.offsetTop ?? 0) + 34, r: window.innerWidth - 14, b: (vv ? vv.offsetTop + vv.height : window.innerHeight) - 22 }
    const w = el.offsetWidth
    const z = el.offsetHeight
    const fit = (x: number, y: number) => ({ left: Math.min(Math.max(x, safe.x), Math.max(safe.x, safe.r - w)), top: Math.min(Math.max(y, safe.y), Math.max(safe.y, safe.b - z)) })
    const place = () => {
      const mid = (safe.x + safe.r) / 2 - w / 2
      if (plain) return fit(mid, (safe.y + safe.b) / 2 - z / 2)
      if (!hole || (low && grown(hole).h + z > safe.b - safe.y)) return fit(mid, safe.b - z)
      const h = grown(hole)
      const g = 16
      const cx = h.x + h.w / 2 - w / 2
      const cy = h.y + h.h / 2 - z / 2
      if (h.y + h.h + g + z <= safe.b) return fit(cx, h.y + h.h + g)
      if (h.y - g - z >= safe.y) return fit(cx, h.y - g - z)
      if (h.x + h.w + g + w <= safe.r) return fit(h.x + h.w + g, cy)
      if (h.x - g - w >= safe.x) return fit(h.x - g - w, cy)
      // something big is lit: at the end with more room
      return fit(cx, h.y - safe.y > safe.b - (h.y + h.h) ? safe.y : safe.b - z)
    }
    const to = place()
    setPos((p) => (p && Math.abs(p.left - to.left) < 1 && Math.abs(p.top - to.top) < 1 ? p : to))
  })
  return (
    <div ref={ref} className="wk-card" role="region" aria-live="polite" aria-label={ui('walkthrough')} data-testid="walk-card" style={pos ?? { left: 14, top: -9999 }}>
      {children}
    </div>
  )
}

/** **words** in bold, the rest plain */
const Bold = ({ text }: { text: string }) => <>{text.split('**').map((part, i) => (i % 2 ? <b key={i}>{part}</b> : part))}</>

const PAGES: Record<string, string> = { '/': 'today', '/documents': 'notebooks', '/tasks': 'tasks', '/planner': 'planner', '/focus': 'focus', '/study': 'study' }

/** "New here? See how Planner works": the first time someone new is on a page */
function Offer() {
  const page = PAGES[useLocation().pathname] ?? ''
  const running = useWalk((s) => !!s.run)
  const [offer, setOffer] = useState('')
  useEffect(() => {
    setOffer('')
    if (!page || running || !isFresh() || offered().includes(page) || seen().includes(page)) return
    let gone: ReturnType<typeof setTimeout>
    const t = setTimeout(() => {
      if (document.querySelector('[role="dialog"], [role="menu"]') || editorOpen()) return
      markOffered(page)
      setOffer(page)
      gone = setTimeout(() => setOffer(''), 14_000)
    }, 1200)
    return () => {
      clearTimeout(t)
      clearTimeout(gone)
    }
  }, [page, running])
  const t = tourInfo(offer)
  if (!t || running) return null
  return createPortal(
    <div className="wk-offer" data-walk data-testid="walk-offer">
      <span>{ui('offer').replace('{title}', t.title)}</span>
      <button type="button" className="wk-next" onClick={() => (setOffer(''), startWalk(t.id))} data-testid="walk-offer-yes">
        {ui('showMe')}
      </button>
      <button type="button" className="wk-no" aria-label={ui('noThanks')} onClick={() => setOffer('')}>
        <X size={16} />
      </button>
    </div>,
    document.body,
  )
}

/** the list in Settings: every tour, with a tick when you've been through it */
function WalkList() {
  const open = useWalk((s) => s.listOpen)
  if (!open) return null
  const done = seen()
  const close = () => useWalk.setState({ listOpen: false })
  const tours = WORDS.tours.map((t) => tourInfo(t.id)!).filter((t) => !t.notebook || hasNotebookTours())
  const row = (t: (typeof tours)[number]) => (
    <button
      key={t.id}
      type="button"
      className="wk-tour"
      data-testid={`walk-tour-${t.id}`}
      onClick={() => {
        close()
        // (after the sheet has gone)
        setTimeout(() => (t.notebook ? void startNotebookTour(t.id) : startWalk(t.id)), 60)
      }}
    >
      <span className="wk-tour-words">
        <b>{t.title}</b>
        <span>{t.line}</span>
      </span>
      {done.includes(t.id) && <Check size={18} className="wk-tick" aria-label={ui('done')} />}
    </button>
  )
  return (
    <PaperSheet open onClose={close} title={ui('walkthrough')} width={520} testid="walk-list">
      <p className="wk-intro">{ui('intro')}</p>
      <div className="wk-tours">{tours.filter((t) => t.id === 'main').map(row)}</div>
      <h3 className="wk-group">{ui('onePage')}</h3>
      <div className="wk-tours">{tours.filter((t) => t.id !== 'main').map(row)}</div>
    </PaperSheet>
  )
}

let checked = false
/** Android, the first time in Samut: the main tour (not for someone who already has notebooks) */
function useFirstTour() {
  useEffect(() => {
    if (!isAndroidApp || checked) return
    const t = setTimeout(() => {
      checked = true
      void (async () => {
        const test = await OrbitNative.selfTest().catch(() => ({ on: false }))
        if (test.on || seen().length || editorOpen() || document.querySelector('[role="dialog"]')) return
        if ((await db.documents.count()) > 3) return
        setFresh()
        startWalk('main')
      })()
    }, 4000)
    return () => clearTimeout(t)
  }, [])
}

export function WalkHost() {
  const run = useWalk((s) => s.run)
  useFirstTour()
  return (
    <>
      {run && <Runner key={run.key} tour={run.tour} />}
      <Offer />
      <WalkList />
    </>
  )
}
