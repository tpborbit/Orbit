/* The frame of the app: on a tablet with a Paper theme, the iPad's folder tabs along the top (ShellPaper.swift);
 * on a phone, the iPhone's five places along the bottom (ShellPhoneBar.swift). */
import { useEffect, useRef, useState } from 'react'
import { useLocation, useNavigate } from 'react-router-dom'
import { useLiveQuery } from 'dexie-react-hooks'
import {
  BookText,
  CalendarDays,
  ChartColumn,
  CirclePlay,
  Ellipsis,
  CircleEllipsis,
  Folder,
  LayoutGrid,
  LibraryBig,
  ListChecks,
  Search,
  Settings,
  Sun,
  Timer,
  Trash2,
  Lightbulb,
  Sparkles,
} from 'lucide-react'
import { openHelp } from '../../features/help/help'
import { db } from '../../db/db'
import { createTask } from '../../db/repo'
import { toDateKey } from '../../lib/util'
import { CustomIcon } from '../../features/icons/customIcons'
import { useOpenDocs } from '../../features/docs/openDocs'
import { parseTaskEntry } from '../../features/tasks/quickEntry'
import { toast } from '../../components/glass/toast'
import { PaperField, PaperSheet, openMenu, type MenuItem } from '.'
import { useHiddenNav } from '../hiddenNav'

/** what + ADD TO TODAY does with the words typed: "lab report fri 3pm" lands on Friday, without a date on today */
export async function addToToday(text: string) {
  if (!text.trim()) return
  const e = parseTaskEntry(text)
  await createTask({ title: e.title, dueDate: e.dueDate ?? toDateKey(), ...(e.dueTime ? { dueTime: e.dueTime } : {}), ...(e.recurrence ? { recurrence: e.recurrence } : {}) })
  if (e.dueDate && e.dueDate !== toDateKey()) toast(`Added for ${new Date(`${e.dueDate}T12:00`).toLocaleDateString(undefined, { weekday: 'long', day: 'numeric', month: 'long' })}`, 'success')
}

function AddTodaySheet({ open, onClose }: { open: boolean; onClose: () => void }) {
  const [text, setText] = useState('')
  useEffect(() => setText(''), [open])
  const add = () => {
    void addToToday(text)
    onClose()
  }
  return (
    <PaperSheet open={open} onClose={onClose} title="Add to today" width={420} confirm={{ label: 'Add', onClick: add, disabled: !text.trim(), testid: 'add-today-add' }}>
      <form
        onSubmit={(e) => {
          e.preventDefault()
          add()
        }}
      >
        <PaperField value={text} onChange={(e) => setText(e.target.value)} placeholder="A task for today" aria-label="A task for today" data-autofocus data-testid="add-today-field" autoCapitalize="sentences" enterKeyHint="done" />
      </form>
    </PaperSheet>
  )
}

/** open notebooks, newest last (for the More menus) */
function useOpenBooks() {
  const ids = useOpenDocs((s) => s.ids)
  const docs = useLiveQuery(() => db.documents.bulkGet(ids), [ids.join()]) ?? []
  return docs.filter((d): d is NonNullable<typeof d> => !!d)
}

const SECTIONS = [
  { name: 'Notebooks', to: '/documents', k: 'notebooks' },
  { name: 'Today', to: '/', k: 'today' },
  { name: 'Planner', to: '/planner', k: 'planner' },
  { name: 'Tasks', to: '/tasks', k: 'tasks' },
  { name: 'Focus', to: '/focus', k: 'focus' },
  { name: 'Study With Me', to: '/study', k: 'study' },
]

const isOn = (to: string, at: string) => (to === '/' ? at === '/' : at === to || at.startsWith(to + '/') || (to === '/tasks' && at.startsWith('/projects')))

export function PaperTabs({ pill }: { pill: React.ReactNode }) {
  const hidden = useHiddenNav((s) => s.hidden)
  const nav = useNavigate()
  const at = useLocation().pathname
  const [adding, setAdding] = useState(false)
  const books = useOpenBooks()
  const tabs = useRef<HTMLElement>(null)
  // the tab you're on stays in sight when they don't all fit (a tablet held upright)
  useEffect(() => {
    const box = tabs.current
    const on = box?.querySelector<HTMLElement>('[aria-current="page"]')
    if (box && on) box.scrollLeft = on.offsetLeft - box.offsetLeft - box.clientWidth / 2 + on.offsetWidth / 2
  }, [at])
  const more = (el: HTMLElement) =>
    openMenu(el, [
      { label: 'My Workspace', icon: <LayoutGrid size={18} />, onClick: () => nav('/workspace') },
      { label: 'Projects', icon: <Folder size={18} />, onClick: () => nav('/projects') },
      { label: 'Recycle Bin', icon: <Trash2 size={18} />, onClick: () => nav('/trash') },
      { label: 'What’s new', icon: <Sparkles size={18} />, onClick: () => openHelp('new') },
      { label: 'Quick tips', icon: <Lightbulb size={18} />, onClick: () => openHelp('tips') },
      ...books.map((d, i) => ({ label: d.title, icon: <BookText size={18} />, onClick: () => nav(`/doc/${d.id}`), separator: i === 0 })),
    ])
  return (
    <div className="pf-top" data-testid="paper-bar">
      <div className="pf-left">
        <button type="button" className="pf-add" onClick={() => setAdding(true)} aria-label="Add to today" data-testid="shell-add-today">
          +<span className="hidden min-[820px]:inline">&nbsp;&nbsp;ADD TO TODAY</span>
        </button>
        <button type="button" className="pf-square" aria-label="Search" onClick={() => nav('/documents?search=1')}>
          <Search size={17} />
        </button>
        <button type="button" className={`pf-square${at === '/analytics' ? ' pf-on' : ''}`} aria-label="Insights" onClick={() => nav('/analytics')}>
          <ChartColumn size={17} />
        </button>
        <button type="button" className={`pf-square${at === '/settings' ? ' pf-on' : ''}`} aria-label="Settings" onClick={() => nav('/settings')}>
          <Settings size={17} />
        </button>
        <button type="button" className="pf-square" aria-label="More" aria-haspopup="menu" onClick={(e) => more(e.currentTarget)}>
          <Ellipsis size={17} />
        </button>
      </div>
      {pill}
      <nav className="pf-tabs" aria-label="Primary" ref={tabs}>
        {SECTIONS.filter((s) => !hidden.includes(s.to)).map((s) => (
          <button key={s.to} type="button" className={`pf-tab pf-tab-${s.k}`} aria-current={isOn(s.to, at) ? 'page' : undefined} onClick={() => nav(s.to)} data-testid={`paper-tab-${s.k}`}>
            {s.name}
          </button>
        ))}
      </nav>
      <AddTodaySheet open={adding} onClose={() => setAdding(false)} />
    </div>
  )
}

const PHONE = [
  { name: 'Notebooks', to: '/documents', icon: LibraryBig },
  { name: 'Today', to: '/', icon: Sun },
  { name: 'Planner', to: '/planner', icon: CalendarDays },
  { name: 'Tasks', to: '/tasks', icon: ListChecks },
]
const REST = [
  { name: 'Focus', to: '/focus', icon: Timer },
  { name: 'Study With Me', to: '/study', icon: CirclePlay },
  { name: 'My Workspace', to: '/workspace', icon: LayoutGrid },
  { name: 'Projects', to: '/projects', icon: Folder },
  { name: 'Insights', to: '/analytics', icon: ChartColumn },
  { name: 'Recycle Bin', to: '/trash', icon: Trash2 },
]

export function PhoneBar() {
  const hidden = useHiddenNav((s) => s.hidden)
  const nav = useNavigate()
  const at = useLocation().pathname
  const books = useOpenBooks()
  const known = PHONE.some((p) => p.to === at)
  const more = (el: HTMLElement) => {
    const items: MenuItem[] = [
      { label: 'Search', icon: <Search size={19} />, onClick: () => nav('/documents?search=1') },
      { label: 'Settings', icon: <Settings size={19} />, checked: at === '/settings', onClick: () => nav('/settings') },
      ...REST.filter((r) => !hidden.includes(r.to)).map((r, i) => ({ label: r.name, icon: <r.icon size={19} />, checked: at === r.to, separator: i === 0, onClick: () => nav(r.to) })),
      { label: 'What’s new', icon: <Sparkles size={19} />, onClick: () => openHelp('new') },
      { label: 'Quick tips', icon: <Lightbulb size={19} />, onClick: () => openHelp('tips') },
      ...books.slice(-6).map((d, i) => ({ label: d.title, icon: <BookText size={19} />, separator: i === 0, onClick: () => nav(`/doc/${d.id}`) })),
    ]
    openMenu(el, items)
  }
  return (
    <div className="pf-bottom" data-testid="phone-bar">
      <nav className="pf-bottom-row" aria-label="Primary">
        {PHONE.filter((p) => !hidden.includes(p.to)).map((p) => (
          <button key={p.to} type="button" className="pf-item" aria-current={at === p.to ? 'page' : undefined} onClick={() => nav(p.to)}>
            <CustomIcon k={`nav:${p.to}`} size={22} fallback={<p.icon size={22} />} />
            <span className="max-w-full truncate">{p.name}</span>
          </button>
        ))}
        <button type="button" className="pf-item" aria-current={known ? undefined : 'page'} aria-haspopup="menu" onClick={(e) => more(e.currentTarget)}>
          <CircleEllipsis size={22} />
          <span>More</span>
        </button>
      </nav>
    </div>
  )
}
