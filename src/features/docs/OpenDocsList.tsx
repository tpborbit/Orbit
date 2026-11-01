import { useLiveQuery } from 'dexie-react-hooks'
import { useNavigate } from 'react-router-dom'
import { X } from 'lucide-react'
import { db } from '../../db/db'
import { PageThumb } from '../../pdf/PageThumb'
import { cx } from '../../lib/util'
import { useOpenDocs } from './openDocs'
import { openWithZoom } from '../../lib/motion'

/** Open documents, for switching quickly (sidebar and the editor's page panel). */
export function OpenDocsList({ currentId, compact, onNavigate, iconsOnly }: { currentId?: string; compact?: boolean; onNavigate?: () => void; iconsOnly?: boolean }) {
  const ids = useOpenDocs((s) => s.ids)
  const close = useOpenDocs((s) => s.close)
  const nav = useNavigate()
  // the result carries the ids it was made for, so a stale result never removes the wrong item
  const res = useLiveQuery(async () => ({ key: ids.join(','), docs: await db.documents.bulkGet(ids) }), [ids.join(',')])
  const fresh = res?.key === ids.join(',')
  const docs = fresh ? res!.docs : []
  const list = ids.map((id, i) => ({ id, d: docs[i] })).filter((x) => x.d)
  // forget documents that were deleted (only when the database has finished answering for these ids)
  if (fresh) for (let i = 0; i < ids.length; i++) if (!docs[i]) queueMicrotask(() => close(ids[i]))
  if (iconsOnly)
    // collapsed sidebar: a small page preview per open notebook
    return (
      <div className="flex flex-col items-center gap-1.5" data-testid="open-docs">
        {list.map(({ id, d }) => (
          <button
            key={id}
            data-doc-cover-of={id}
            onClick={(e) => {
              onNavigate?.()
              if (id === currentId) return
              openWithZoom(e.currentTarget, () => nav(`/doc/${id}`))
            }}
            title={d!.title}
            aria-label={`Open ${d!.title}`}
            aria-current={id === currentId}
            className={cx('glass-control w-9 shrink-0 rounded-[6px] p-0.5', id === currentId && 'ring-2 ring-[var(--accent)]')}
            data-testid="open-doc"
          >
            {d!.pages[0] ? <PageThumb doc={d!} page={d!.pages[0]} className="pointer-events-none w-full overflow-hidden rounded-[3px] border border-black/10" /> : <span className="block aspect-[3/4] rounded-[3px] bg-[var(--hover)]" />}
          </button>
        ))}
      </div>
    )
  if (!list.length) return <p className="px-2 py-2 text-[12px] text-[var(--text-3)]">Documents you open appear here.</p>
  return (
    <div className="flex flex-col gap-1" data-testid="open-docs">
      {list.map(({ id, d }) => (
        <div key={id} className={cx('group flex items-center gap-1 rounded-[12px] pr-0.5', id === currentId ? 'bg-[var(--accent-soft)]' : '')} data-testid="open-doc">
          <button
            onClick={(e) => {
              onNavigate?.()
              if (id === currentId) return
              const thumb = e.currentTarget.querySelector<HTMLElement>('[data-doc-cover-of]')
              openWithZoom(thumb ?? e.currentTarget, () => nav(`/doc/${id}`))
            }}
            aria-current={id === currentId}
            className={cx('glass-control flex min-w-0 flex-1 items-center gap-2 rounded-[12px] px-1.5 py-1 text-left', id === currentId && 'text-[var(--accent-text)]')}
            title={d!.title}
          >
            {!compact && d!.pages[0] && (
              <span className="w-7 shrink-0" data-doc-cover-of={id}>
                <PageThumb doc={d!} page={d!.pages[0]} className="pointer-events-none w-full overflow-hidden rounded-[3px] border border-black/10" />
              </span>
            )}
            <span className="min-w-0 flex-1 truncate text-[13px] font-medium">{d!.title}</span>
          </button>
          <button aria-label={`Close ${d!.title}`} onClick={() => close(id)} className="glass-control flex h-7 w-7 shrink-0 items-center justify-center rounded-full text-[var(--text-3)]">
            <X size={14} />
          </button>
        </div>
      ))}
    </div>
  )
}
