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
  { to: '/workspace', label: 'My Workspace', icon: (s) => <LayoutGrid size={s} />, dock: true },
  { to: '/planner', label: 'Planner', icon: (s) => <CalendarDays size={s} /> },
  { to: '/tasks', label: 'Tasks', icon: (s) => <ListChecks size={s} />, dock: true },
  { to: '/projects', label: 'Projects', icon: (s) => <FolderKanban size={s} /> },
  { to: '/focus', label: 'Focus', icon: (s) => <Timer size={s} />, dock: true },
  { to: '/study', label: 'Study With Me', icon: (s) => <Clapperboard size={s} /> },
  { to: '/documents', label: 'Notebooks & Docs', icon: (s) => <NotebookPen size={s} /> },
  { to: '/analytics', label: 'Analytics', icon: (s) => <ChartColumn size={s} /> },
  { to: '/settings', label: 'Settings', icon: (s) => <Settings size={s} /> },
]
