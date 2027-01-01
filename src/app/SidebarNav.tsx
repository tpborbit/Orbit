/* The sidebar's list (the themes that have a sidebar), as on the iPad (ShellSidebar.swift): groups that fold, and
 * the folders under Notebooks with an arrow. An order of your own (Settings) is shown as one list, as you made it. */
import { useState } from 'react'
import { NavLink, useLocation } from 'react-router-dom'
import { useLiveQuery } from 'dexie-react-hooks'
import { ChevronDown, ChevronRight, Folder } from 'lucide-react'
import { db } from '../db/db'
import { CustomIcon } from '../features/icons/customIcons'
import { useSettings } from '../stores/settings'
import { cx } from '../lib/util'
import { NAV, orderNav, type NavItem } from './nav'

const GROUPS: Array<{ name: string; routes: string[] }> = [
  { name: 'Library', routes: ['/', '/documents', '/workspace'] },
  { name: 'Plan', routes: ['/planner', '/tasks', '/projects'] },
  { name: 'Study', routes: ['/focus', '/study'] },
  { name: 'Review', routes: ['/analytics', '/trash'] },
]

const KEY = 'orbit-sidebar-closed'
const load = (): string[] => {
  try {
    const v = JSON.parse(localStorage.getItem(KEY) ?? '[]')
    return Array.isArray(v) ? v : []
  } catch {
    return []
  }
}

export function SidebarNav({ expanded }: { expanded: boolean }) {
  const order = useSettings().navOrder
  const items = orderNav(order)
  const own = items.some((n, i) => n.to !== NAV[i].to)
  const [closed, setClosed] = useState(load)
  const fold = (what: string) => {
    const next = closed.includes(what) ? closed.filter((x) => x !== what) : [...closed, what]
    localStorage.setItem(KEY, JSON.stringify(next))
    setClosed(next)
  }
  const loc = useLocation()
  const folder = loc.pathname === '/documents' ? new URLSearchParams(loc.search).get('folder') : null
  const folders = useLiveQuery(() => db.folders.toArray(), []) ?? []
  const top = folders
    .filter((f) => !f.parentId)
    .sort((a, b) => a.name.localeCompare(b.name))
    .slice(0, 12)
  const foldersOpen = !closed.includes('folders')

  const row = (n: NavItem) => {
    const link = (
      <NavLink
        key={n.to}
        to={n.to}
        data-nav={n.to}
        end={n.to === '/'}
        title={expanded ? undefined : n.label}
        className={({ isActive }) =>
          cx(
            'glass-control flex h-11 min-w-0 shrink-0 items-center gap-3 rounded-[12px] text-[15px] font-medium',
            expanded ? 'px-3' : 'justify-center',
            isActive && !(n.to === '/documents' && folder) ? 'bg-[var(--accent-soft)] text-[var(--accent-text)]' : 'text-[var(--text-2)]',
          )
        }
      >
        <CustomIcon k={`nav:${n.to}`} size={20} fallback={n.icon(20)} />
        {/* (beside the arrow there is room for the iPad's shorter name) */}
        {expanded && <span className="truncate">{n.to === '/documents' && top.length ? 'Notebooks' : n.label}</span>}
      </NavLink>
    )
    if (n.to !== '/documents' || !expanded || !top.length) return link
    return (
      <div key={n.to} className="flex shrink-0 flex-col gap-0.5">
        <div className="flex items-center [&>a]:flex-1 [&>a]:shrink">
          {link}
          <button type="button" className="glass-control flex h-11 w-10 shrink-0 items-center justify-center rounded-[12px] text-[var(--text-3)]" onClick={() => fold('folders')} aria-expanded={foldersOpen} aria-label={foldersOpen ? 'Hide folders' : 'Show folders'}>
            {foldersOpen ? <ChevronDown size={16} /> : <ChevronRight size={16} />}
          </button>
        </div>
        {foldersOpen && (
          <div className="flex flex-col" data-testid="sidebar-folders">
            {top.map((f) => (
              <NavLink
                key={f.id}
                to={`/documents?folder=${f.id}`}
                data-testid="sidebar-folder"
                className={cx('glass-control flex min-h-10 items-center gap-2.5 rounded-[10px] pr-2 pl-7 text-[14px]', folder === f.id ? 'bg-[var(--accent-soft)] text-[var(--accent-text)]' : 'text-[var(--text-2)]')}
              >
                <Folder size={16} className="shrink-0" style={{ color: f.color || 'var(--accent)' }} />
                <span className="truncate">{f.name}</span>
              </NavLink>
            ))}
          </div>
        )}
      </div>
    )
  }

  // narrow (icons only) or your own order: one list
  if (!expanded || own) return <>{items.map(row)}</>
  return (
    <>
      {GROUPS.map((g) => {
        const open = !closed.includes(g.name)
        return (
          <div key={g.name} className="flex shrink-0 flex-col gap-0.5">
            <button type="button" className="flex min-h-9 items-center justify-between rounded-[10px] px-3 text-[11px] font-semibold tracking-wide text-[var(--text-3)] uppercase" onClick={() => fold(g.name)} aria-expanded={open} aria-label={`${g.name}, ${open ? 'shown' : 'hidden'}`}>
              {g.name}
              {open ? <ChevronDown size={14} /> : <ChevronRight size={14} />}
            </button>
            {open && items.filter((n) => g.routes.includes(n.to)).map(row)}
          </div>
        )
      })}
      {items.filter((n) => !GROUPS.some((g) => g.routes.includes(n.to))).map(row)}
    </>
  )
}
