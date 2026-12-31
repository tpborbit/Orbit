import { useEffect } from 'react'
import { useLiveQuery } from 'dexie-react-hooks'
import { db } from '../../db/db'
import type { CardCover } from '../../db/types'
import { cx } from '../../lib/util'

/** pictures on a card (Anki decks, notebook pictures), from the app's files; `cover`: labels hidden until `shown` */
export function CardPictures({ ids, cover, shown }: { ids?: string[]; cover?: CardCover; shown?: boolean }) {
  const urls = useLiveQuery(async () => {
    if (!ids?.length) return []
    const files = await db.files.bulkGet(ids)
    return files.filter((f): f is NonNullable<typeof f> => !!f).map((f) => URL.createObjectURL(f.blob))
  }, [ids?.join(',')])
  useEffect(() => () => urls?.forEach((u) => URL.revokeObjectURL(u)), [urls])
  if (!urls?.length) return null
  return (
    <span className="flex flex-wrap justify-center gap-2" data-testid="card-pictures">
      {urls.map((u) => (
        <span key={u} className="relative inline-block overflow-hidden rounded-[10px]">
          <img src={u} alt="" className={cx('max-w-full object-contain', cover ? 'max-h-[340px]' : 'max-h-[200px]')} />
          {cover?.boxes.map(([x, y, w, h], i) => {
            const asks = i === cover.at
            return (
              <span
                key={i}
                data-testid={asks ? 'card-cover-asked' : 'card-cover'}
                className={cx('absolute rounded-[3px] border-2', asks ? 'border-[var(--accent)]' : 'border-[#8a8f98]', asks ? !shown && 'bg-[var(--accent)]' : 'bg-[#c9ccd1]')}
                style={{ left: `${x * 100}%`, top: `${y * 100}%`, width: `${w * 100}%`, height: `${h * 100}%` }}
              />
            )
          })}
        </span>
      ))}
    </span>
  )
}

/** sound clips on a card (Anki), played with the answer */
export function CardSounds({ ids }: { ids?: string[] }) {
  const urls = useLiveQuery(async () => {
    if (!ids?.length) return []
    const files = await db.files.bulkGet(ids)
    return files.filter((f): f is NonNullable<typeof f> => !!f).map((f) => URL.createObjectURL(f.blob))
  }, [ids?.join(',')])
  useEffect(() => () => urls?.forEach((u) => URL.revokeObjectURL(u)), [urls])
  if (!urls?.length) return null
  return (
    <span className="flex flex-col items-center gap-1" onClick={(e) => e.stopPropagation()}>
      {urls.map((u) => (
        <audio key={u} src={u} controls className="h-8" />
      ))}
    </span>
  )
}
