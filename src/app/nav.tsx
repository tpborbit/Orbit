import {
  ChartColumn,
  CalendarDays,
  FolderKanban,
  House,
  LayoutGrid,
  ListChecks,
  NotebookPen,
  Settings,
  Timer,
  Clapperboard,
  Trash2,
} from 'lucide-react'
import type { ReactNode } from 'react'

export interface NavItem {
  to: string
  label: string
  icon: (size: number) => ReactNode
  /** shown in the phone dock */
  dock?: boolean
}

export const NAV: NavItem[] = [
  { to: '/', label: 'Home', icon: (s) => <House size={s} />, dock: true },
  { to: '/documents', label: 'Notebooks & Docs', icon: (s) => <NotebookPen size={s} /> },
  { to: '/workspace', label: 'My Workspace', icon: (s) => <LayoutGrid size={s} />, dock: true },
  { to: '/planner', label: 'Planner', icon: (s) => <CalendarDays size={s} /> },
  { to: '/tasks', label: 'Tasks', icon: (s) => <ListChecks size={s} />, dock: true },
  { to: '/projects', label: 'Projects', icon: (s) => <FolderKanban size={s} /> },
  { to: '/focus', label: 'Focus', icon: (s) => <Timer size={s} />, dock: true },
  { to: '/study', label: 'Study With Me', icon: (s) => <Clapperboard size={s} /> },
  { to: '/analytics', label: 'Analytics', icon: (s) => <ChartColumn size={s} /> },
  { to: '/trash', label: 'Recycle Bin', icon: (s) => <Trash2 size={s} /> },
  { to: '/settings', label: 'Settings', icon: (s) => <Settings size={s} /> },
]

/** the sidebar in the user's order (Settings → Sidebar menu); new/unknown items keep their default place */
export function orderNav(order: string[] | undefined): NavItem[] {
  if (!order?.length) return NAV
  const rank = new Map(order.map((to, i) => [to, i]))
  const known = NAV.filter((n) => rank.has(n.to)).sort((a, b) => rank.get(a.to)! - rank.get(b.to)!)
  // items the saved order doesn't know yet go after the item they follow by default
  const out = [...known]
  NAV.forEach((n, i) => {
    if (rank.has(n.to)) return
    const prev = NAV.slice(0, i).reverse().find((p) => out.includes(p))
    out.splice(prev ? out.indexOf(prev) + 1 : 0, 0, n)
  })
  return out
}
