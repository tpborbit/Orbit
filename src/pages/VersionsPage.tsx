/* Version history of one notebook (the iPad's native screen shows the same list). */
import { useLiveQuery } from 'dexie-react-hooks'
import { format, formatDistanceToNow } from 'date-fns'
import { Copy, History, RotateCcw } from 'lucide-react'
import { useNavigate, useSearchParams } from 'react-router-dom'
import { db } from '../db/db'
import { restoreVersion } from '../features/versions/versions'
import { Page, PageHeader } from '../components/Page'
import { EmptyState, GlassButton, GlassPanel, confirmDialog, toast } from '../components/glass'

export function VersionsPage() {
  const [params] = useSearchParams()
  const docId = params.get('doc') ?? ''
  const nav = useNavigate()
  const doc = useLiveQuery(() => db.documents.get(docId), [docId])
  const list = useLiveQuery(() => db.versions.where('docId').equals(docId).toArray().then((l) => l.sort((a, b) => b.at - a.at)), [docId]) ?? []
  return (
    <Page>
      <PageHeader title="Version history" subtitle={`${doc?.title ?? 'Notebook'} · kept on this device: every 10 minutes for 2 hours, hourly for a day, daily for 30 days`} />
      {list.length === 0 ? (
        <EmptyState icon={<History size={30} />} title="No versions yet" body="Versions are saved while you write, every few minutes." />
      ) : (
        <GlassPanel>
          <ul className="divide-y divide-[var(--separator)]">
            {list.map((v, i) => (
              <li key={v.id} className="flex flex-wrap items-center gap-3 px-4 py-3">
                <div className="min-w-0 flex-1">
                  <div className="text-[15px] font-medium">{format(new Date(v.at), 'd MMM yyyy, HH:mm')}{i === 0 ? ' · latest' : ''}</div>
                  <div className="text-[12px] text-[var(--text-2)]">
                    {formatDistanceToNow(new Date(v.at), { addSuffix: true })} · {v.pages} page{v.pages === 1 ? '' : 's'} · {v.changed} change{v.changed === 1 ? '' : 's'}
                  </div>
                </div>
                <GlassButton size="sm" variant="glass" icon={<Copy size={15} />} onClick={async () => {
                  const id = await restoreVersion(v.id, true)
                  if (id) nav(`/doc/${id}`)
                }}>
                  Open as a copy
                </GlassButton>
                <GlassButton size="sm" variant="glass" icon={<RotateCcw size={15} />} onClick={async () => {
                  if (!(await confirmDialog({ title: 'Restore this version?', body: 'The notebook goes back to how it was then. How it is now is saved first, so you can come back to it.', confirmLabel: 'Restore' }))) return
                  await restoreVersion(v.id, false)
                  toast('Version restored')
                }}>
                  Restore
                </GlassButton>
              </li>
            ))}
          </ul>
        </GlassPanel>
      )}
    </Page>
  )
}
