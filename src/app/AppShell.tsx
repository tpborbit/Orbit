import { CustomIcon } from '../features/icons/customIcons'
import { useEffect, useState, type ReactNode } from 'react'
import { NavLink, useLocation, useNavigate } from 'react-router-dom'
import { PaperTabs, PhoneBar } from './paper/Frame'
import { AskHost, MenuHost } from './paper'
import { listenForBack } from './paper/back'
import { useAndroidBars } from './paper/androidBars'
import { useMedia } from '../lib/useMedia'
import { useSettings } from '../stores/settings'
import { uiStyleOf } from '../lib/accent'
import { PanelLeftClose, PanelLeftOpen, Timer } from 'lucide-react'
import { orderNav } from './nav'
import { useSettings as useNavSettings } from '../stores/settings'
import { cx, formatClock } from '../lib/util'
import { MODE_LABEL, useFocus } from '../stores/focus'
import { remaining } from '../lib/timer'
import { StudyDock } from '../features/study/StudyDock'
import { RecordingPill } from '../features/recording/RecordingUI'
import { OpenDocsList } from '../features/docs/OpenDocsList'
import { useOpenDocs } from '../features/docs/openDocs'
import { useActiveRecordKey } from '../features/recording/recorder'
import { nativeShellEnabled, useNativeShell, useNativeShellBridge } from '../features/nativeShell/nativeShell'
import { isAndroidApp, isIosApp, OrbitNative } from '../native'
import { watchReminders } from '../features/tasks/reminders'
import { HelpHost } from '../features/help/help'
import { setGate } from '../features/nativeShell/nativeGate'

/** the tabbed notebook of the app icon */
function OrbitMark({ size = 28 }: { size?: number }) {
  return (
    <svg width={size} height={size} viewBox="0 0 28 28" aria-hidden>
      {['#f2c14e', '#4fa58b', '#ee7458'].map((c, i) => (
        <rect key={c} x="21" y={4.5 + i * 6.6} width="6" height="5.8" rx="1.6" fill={c} />
      ))}
      <path d="M4.8 1.5h16.9a2.8 2.8 0 0 1 2.8 2.8v19.4a2.8 2.8 0 0 1-2.8 2.8H4.8a.8.8 0 0 1-.8-.8V2.3a.8.8 0 0 1 .8-.8z" fill="var(--accent)" />
      {[5, 11, 17, 23].map((y) => (
        <g key={y}>
          <circle cx="6.5" cy={y} r="1.1" fill="#fff8ea" />
          <rect x="1" y={y - 0.8} width="5.4" height="1.6" rx="0.8" fill="var(--accent)" />
        </g>
      ))}
      <rect x="10.5" y="5.5" width="10.5" height="5.8" rx="1.4" fill="#fff8ea" />
    </svg>
  )
}

function useNav() {
  return orderNav(useNavSettings().navOrder)
}

function Sidebar({ expanded, onToggle }: { expanded: boolean; onToggle: () => void }) {
  const NAV = useNav()
  const openCount = useOpenDocs((s) => s.ids.length)
  return (
    <aside
      className={cx(
        'glass glass-lg z-30 m-3 mr-0 flex shrink-0 flex-col rounded-[26px] py-3 transition-[width] duration-300 ease-[var(--spring)]',
        expanded ? 'w-[232px]' : 'w-[68px]',
      )}
      aria-label="Primary"
    >
      <div className={cx('mb-3 flex items-center gap-2 px-4', !expanded && 'justify-center px-0')}>
        <OrbitMark />
        {expanded && <span className="text-[19px] font-semibold tracking-tight">Samut</span>}
      </div>
      <nav className="scroll-y no-scrollbar flex flex-1 flex-col gap-0.5 px-2">
        {NAV.map((n) => (
          <NavLink
            key={n.to}
            to={n.to}
            end={n.to === '/'}
            title={expanded ? undefined : n.label}
            className={({ isActive }) =>
              cx(
                'glass-control flex h-11 items-center gap-3 rounded-[12px] text-[15px] font-medium',
                expanded ? 'px-3' : 'justify-center',
                isActive ? 'bg-[var(--accent-soft)] text-[var(--accent-text)]' : 'text-[var(--text-2)]',
              )
            }
          >
            <CustomIcon k={`nav:${n.to}`} size={20} fallback={n.icon(20)} />
            {expanded && <span className="truncate">{n.label}</span>}
          </NavLink>
        ))}
        {openCount > 0 && (
          // open notebooks stay one tap away — also when the sidebar is collapsed
          <div className="mt-3 border-t hairline pt-2" data-testid="sidebar-open-docs">
            {expanded && <div className="px-3 pb-1 text-[11px] font-semibold tracking-wide text-[var(--text-3)] uppercase">Open</div>}
            {/* up to about six notebooks show; more scroll inside this box, so the sidebar keeps its size */}
            <div className={cx('overflow-y-auto overscroll-contain', expanded ? 'max-h-[248px] px-0.5' : 'max-h-[300px]')} data-testid="open-docs-scroll">
              <OpenDocsList iconsOnly={!expanded} />
            </div>
          </div>
        )}
      </nav>
      <button
        onClick={onToggle}
        className={cx('glass-control mx-2 mt-2 flex h-10 items-center gap-3 rounded-[12px] text-[var(--text-3)]', expanded ? 'px-3' : 'justify-center')}
        aria-label={expanded ? 'Collapse sidebar' : 'Expand sidebar'}
      >
        {expanded ? <PanelLeftClose size={18} /> : <PanelLeftOpen size={18} />}
        {expanded && <span className="text-[13px]">Collapse</span>}
      </button>
    </aside>
  )
}

/** Floating pill showing a running focus session anywhere in the app. */
export function FocusPill({ className }: { className?: string }) {
  const timer = useFocus((s) => s.timer)
  const now = useFocus((s) => s.now)
  const nav = useNavigate()
  if (timer.status === 'idle') return null
  return (
    <button
      onClick={() => nav('/focus')}
      className={cx(
        'glass glass-lg glass-control anim-pop flex h-10 items-center gap-2 rounded-full px-4 text-[14px] font-semibold tabular-nums',
        className,
      )}
      aria-label="Open focus timer"
    >
      <Timer size={16} className={timer.mode === 'focus' ? 'text-[var(--accent-text)]' : 'text-[var(--success)]'} />
      {formatClock(remaining(timer, now))}
      <span className="text-[12px] font-medium text-[var(--text-2)]">
        {timer.status === 'paused' ? 'Paused' : MODE_LABEL[timer.mode]}
      </span>
    </button>
  )
}

/**
 * iPad: Orbit opens where you left it — the page, or the notebook (at its page) you were in. The last place is
 * remembered as you go; at start, a window that opens on the home page goes there instead.
 */
const LAST_KEY = 'orbit-last-place'
let restored = false
function useReopenWhereLeft(where: string) {
  const nav = useNavigate()
  useEffect(() => {
    if (!isIosApp && !isAndroidApp) return
    if (!restored) {
      restored = true
      let last = ''
      try {
        last = localStorage.getItem(LAST_KEY) ?? ''
      } catch {
        /* private */
      }
      if ((where === '/' || where === '') && last && last !== '/' && /^\/(doc|board|documents|today|planner|calendar|tasks|projects|focus|study|workspace|settings|insights)/.test(last)) {
        nav(last, { replace: true })
        return
      }
    }
    // not the passing pages (sign-in links, imports)
    if (/^\/(approve|shared|auth)/.test(where)) return
    try {
      localStorage.setItem(LAST_KEY, where)
    } catch {
      /* private */
    }
  }, [where, nav])
}

export function AppShell({ children }: { children: ReactNode }) {
  // a tablet has the width for tabs or a sidebar; a phone (also on its side) has the bar along the bottom
  const tablet = useMedia('(min-width: 600px) and (min-height: 480px)')
  const phone = !tablet
  const paper = uiStyleOf(useSettings()) === 'paper'
  const [expanded, setExpanded] = useState(() => localStorage.getItem('orbit-sidebar') !== 'collapsed')
  const wide = useMedia('(min-width: 900px)')
  const loc = useLocation()
  useReopenWhereLeft(loc.pathname + loc.search)
  const activeRecordKey = useActiveRecordKey((s) => s.key)
  // Editors (boards & documents) take the full screen; they render their own back button.
  const immersive = /^\/(board|doc)\//.test(loc.pathname)
  // iPad app: the sidebar (and Notebooks / Settings) are native; web pages sit beside it
  useNativeShellBridge()
  const shell = useNativeShell()
  // iPad app: until the native layout has started (a moment at launch), show nothing rather than the old web pages
  const [shellWait, setShellWait] = useState(() => nativeShellEnabled())
  useEffect(() => {
    if (!shellWait) return
    if (shell.active) return setShellWait(false)
    // (iPad: waited for as long as it takes, under the start screen. After 3 s the old web pages came up instead,
    // whenever starting took longer)
    if (isIosApp) return
    const t = setTimeout(() => setShellWait(false), 3000)
    return () => clearTimeout(t)
  }, [shell.active, shellWait])
  // iPad: the native start screen goes once your page is drawn
  useEffect(() => {
    if (shellWait) return
    const t = setTimeout(() => setGate({ kind: 'none' }), 120)
    return () => clearTimeout(t)
  }, [shellWait])
  useEffect(listenForBack, [])
  // Android: reminders of timed tasks and events; a tapped one opens its page
  const goTo = useNavigate()
  useEffect(() => {
    if (!isAndroidApp) return
    const stop = watchReminders((list, ask) => void OrbitNative.setReminders({ json: JSON.stringify(list), ask }).catch(() => {}))
    const tapped = OrbitNative.addListener('openPath', (d) => goTo(d.path))
    return () => {
      stop()
      void tapped.then((h) => h.remove())
    }
  }, [goTo])
  // without the native layout (Android, the website): a study day missed still moves its tasks on
  useEffect(() => {
    if (nativeShellEnabled()) return
    let stop = () => {}
    let gone = false
    void import('../features/studyPlan/autoCatchUp').then((m) => !gone && (stop = m.startExamCatchUp()))
    return () => {
      gone = true
      stop()
    }
  }, [])
  // a page the native layout draws itself (Paper / sidebar pages): nothing underneath it, so the older web
  // version never shows through (switching notebooks, Split View, a sheet closing)
  // (iPad: every page but the passing ones is drawn natively, also while the native side hasn't said so yet: back from a
  // notebook the old web page showed for a while)
  const coveredByNative = (isIosApp && !immersive && !/^\/(shared|approve)/.test(loc.pathname)) || (shell.active && shell.native && !immersive) || (shellWait && !shell.active)
  const toggle = () => {
    const next = !expanded
    setExpanded(next)
    localStorage.setItem('orbit-sidebar', next ? 'expanded' : 'collapsed')
  }
  const framed = !immersive && !shell.active
  const tabs = framed && paper && tablet
  // the floating timer sits over a page's top right corner: the header keeps clear of it
  const timing = useFocus((s) => s.timer.status !== 'idle')
  const bar = framed && phone
  useAndroidBars(immersive, tabs, bar)
  const onFocus = loc.pathname.startsWith('/focus')
  return (
    <div className="pf-desk-root flex h-dvh overflow-hidden" style={shell.active && !immersive ? { paddingLeft: shell.width, paddingTop: shell.top, paddingBottom: shell.bottom } : undefined}>
      {framed && tablet && !paper && <Sidebar expanded={expanded && wide} onToggle={toggle} />}
      <div className={cx('flex min-w-0 flex-1 flex-col', framed && 'pf-desk', tabs && 'pf-tabs-on')}>
        {tabs && <PaperTabs pill={!onFocus && <FocusPill className="pf-pill" />} />}
        <main className={cx('relative min-h-0 min-w-0 flex-1 overflow-hidden', framed && 'pf-sheet-page')} data-pill-top={(!onFocus && framed && !tabs && !phone && timing) || undefined}>
          <div key={loc.pathname.split('/')[1]} className="page-enter h-full">
            {coveredByNative ? null : children}
          </div>
          {!onFocus && framed && !tabs && <FocusPill className={cx('absolute right-4 z-30', phone ? 'bottom-3' : 'top-3')} />}
        </main>
        {bar && <PhoneBar />}
      </div>
      <StudyDock bottomOffset={bar ? 68 : 12} />
      <RecordingPill hiddenFor={activeRecordKey} />
      <MenuHost />
      <AskHost />
      <HelpHost />
    </div>
  )
}
