/* Settings › Sidebar & icons: sections taken out of the menu, on this device (ShellSidebar.hidden on the iPad).
 * Notebooks, Today and Settings always show. */
import { create } from 'zustand'

const KEY = 'orbit-hidden-nav'
function load(): string[] {
  try {
    const v = JSON.parse(localStorage.getItem(KEY) ?? '[]')
    return Array.isArray(v) ? v.filter((x) => x !== '/' && x !== '/documents' && x !== '/settings') : []
  } catch {
    return []
  }
}

export const useHiddenNav = create<{ hidden: string[]; show: (to: string, on: boolean) => void }>((set, get) => ({
  hidden: typeof localStorage === 'undefined' ? [] : load(),
  show: (to, on) => {
    const hidden = on ? get().hidden.filter((x) => x !== to) : [...new Set([...get().hidden, to])]
    localStorage.setItem(KEY, JSON.stringify(hidden))
    set({ hidden })
  },
}))
