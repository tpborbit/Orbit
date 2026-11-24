import { create } from 'zustand'
import { persist } from 'zustand/middleware'

const MAX = 10

/**
 * Open documents, shown like Goodnotes' tabs. The order only changes when the person drags a tab:
 * a newly opened document joins at the end, and opening one that is already there leaves the list alone.
 */
export const useOpenDocs = create<{ ids: string[]; open: (id: string) => void; close: (id: string) => void; move: (from: number, to: number) => void }>()(
  persist(
    (set) => ({
      ids: [],
      open: (id) =>
        set((s) => {
          if (s.ids.includes(id)) return s
          const ids = [...s.ids, id]
          return { ids: ids.length > MAX ? ids.slice(ids.length - MAX) : ids }
        }),
      close: (id) => set((s) => ({ ids: s.ids.filter((x) => x !== id) })),
      move: (from, to) =>
        set((s) => {
          if (from === to || from < 0 || from >= s.ids.length) return s
          const ids = [...s.ids]
          const [x] = ids.splice(from, 1)
          ids.splice(Math.max(0, Math.min(ids.length, to)), 0, x)
          return { ids }
        }),
    }),
    { name: 'orbit-open-docs' },
  ),
)
