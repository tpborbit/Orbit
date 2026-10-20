import { useMemo, useState, type ReactNode } from 'react'
import { Search } from 'lucide-react'
import { GlassButton, GlassDialog, EmptyState } from './glass'

export interface PickerItem {
  id: string
  title: string
  subtitle?: string
  icon?: ReactNode
}

/** Searchable single-choice list dialog. */
export function PickerDialog({
  open,
  title,
  items,
  onPick,
  onClose,
  createLabel,
  onCreate,
  emptyText = 'Nothing here yet.',
}: {
  open: boolean
  title: string
  items: PickerItem[]
  onPick: (id: string) => void
  onClose: () => void
  createLabel?: string
  onCreate?: (query: string) => void
  emptyText?: string
}) {
  const [q, setQ] = useState('')
  const filtered = useMemo(() => {
    const s = q.trim().toLowerCase()
    return s ? items.filter((i) => (i.title + ' ' + (i.subtitle ?? '')).toLowerCase().includes(s)) : items
  }, [items, q])
  return (
    <GlassDialog open={open} onClose={onClose} title={title} width={460}>
      <div className="sticky top-0 z-10 mb-2 flex items-center gap-2 pb-1">
        <div className="relative flex-1">
          <Search size={16} className="absolute top-1/2 left-3 -translate-y-1/2 text-[var(--text-3)]" />
          <input className="field w-full pl-9" placeholder="Search" value={q} onChange={(e) => setQ(e.target.value)} data-autofocus />
        </div>
        {onCreate && (
          <GlassButton
            variant="primary"
            size="md"
            onClick={() => {
              onCreate(q.trim())
              setQ('')
            }}
          >
            {createLabel ?? 'New'}
          </GlassButton>
        )}
      </div>
      {!filtered.length ? (
        <EmptyState icon={<Search size={24} />} title={q ? 'No matches' : emptyText} />
      ) : (
        <ul className="flex flex-col gap-0.5">
          {filtered.map((i) => (
            <li key={i.id}>
              <button
                className="glass-control flex w-full items-center gap-3 rounded-[12px] px-3 py-2.5 text-left"
                onClick={() => {
                  onPick(i.id)
                  setQ('')
                }}
              >
                {i.icon && <span className="shrink-0 text-[var(--text-2)]">{i.icon}</span>}
                <span className="min-w-0 flex-1">
                  <span className="block truncate text-[15px] font-medium">{i.title}</span>
                  {i.subtitle && <span className="block truncate text-[12px] text-[var(--text-2)]">{i.subtitle}</span>}
                </span>
              </button>
            </li>
          ))}
        </ul>
      )}
    </GlassDialog>
  )
}
