import { create } from 'zustand'
import { persist } from 'zustand/middleware'

/** Recently opened documents, shown like Goodnotes' tabs (newest first, max 10). */
export const useOpenDocs = create<{ ids: string[]; open: (id: string) => void; close: (id: string) => void }>()(
  persist(
    (set) => ({
      ids: [],
      open: (id) => set((s) => (s.ids[0] === id ? s : { ids: [id, ...s.ids.filter((x) => x !== id)].slice(0, 10) })),
      close: (id) => set((s) => ({ ids: s.ids.filter((x) => x !== id) })),
    }),
    { name: 'orbit-open-docs' },
  ),
)
