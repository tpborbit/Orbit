/* Study options (iPad: ShellCardOptions): one small page; each line is a menu, a choice is saved and used at once. */
import { useLiveQuery } from 'dexie-react-hooks'
import { ChevronsUpDown } from 'lucide-react'
import { db } from '../../db/db'
import { PaperGroup, PaperRow, PaperSheet, askText, openMenu, type MenuItem } from '../../app/paper'
import { useSettings } from '../../stores/settings'
import { setNewPerDay, setStudyOptions } from './cards'
import { cardsInfo } from './summary'
import { choiceOf, type Choice } from './session'

const ORDER = [['Due first', 'due'], ['Random', 'random'], ['Deck order', 'deck']] as const
const SHOW = [['Question', 'front'], ['Answer', 'back'], ['Mixed', 'mixed']] as const
const WHICH = [['Due now', 'due'], ['All cards', 'all'], ['Only hard ones', 'hard']] as const

export function OptionsSheet({ deck, choice, onChange, onClose }: { deck: string; choice?: Choice; onChange?: (c: Choice, perDay?: Record<string, number>) => void; onClose: () => void }) {
  const settings = useSettings()
  const info = useLiveQuery(async () => cardsInfo(await db.cards.where('deck').equals(deck).toArray(), await db.tasks.toArray(), new Date(), settings.newCardsPerDay).decks[0], [deck, settings.newCardsPerDay])
  const c = choice ?? choiceOf(settings.cardStudy?.[deck])
  const own = settings.newCardsPerDay?.[deck]
  const set = (patch: Partial<Choice>) => {
    void setStudyOptions(deck, patch)
    onChange?.({ ...c, ...patch })
  }
  const setNew = (n: number | null) => {
    void setNewPerDay(deck, n)
    const { [deck]: _old, ...rest } = settings.newCardsPerDay ?? {}
    onChange?.({ ...c }, n === null ? rest : { ...rest, [deck]: n })
  }
  const list = (pairs: ReadonlyArray<readonly [string, string]>, field: 'order' | 'show' | 'which'): MenuItem[] =>
    pairs.map(([label, v]) => ({ label, checked: c[field] === v, onClick: () => set({ [field]: v } as Partial<Choice>) }))
  const name = (pairs: ReadonlyArray<readonly [string, string]>, v: string) => pairs.find((p) => p[1] === v)?.[0] ?? pairs[0][0]
  const COUNTS = [0, 10, 20, 50, 100]
  const counts = (): MenuItem[] => [
    ...COUNTS.map((n) => ({ label: n ? String(n) : 'All', checked: c.count === n, onClick: () => set({ count: n }) })),
    {
      label: COUNTS.includes(c.count) ? 'Other…' : `Other… (${c.count})`,
      checked: !COUNTS.includes(c.count),
      onClick: () => askText({ title: 'Cards each time', placeholder: 'Like 30', done: (v) => Number(v) > 0 && set({ count: Math.min(999, Math.round(Number(v))) }) }),
    },
  ]
  const news = (): MenuItem[] => {
    const numbers = [5, 10, 20, 50]
    if (own && !numbers.includes(own)) numbers.push(own)
    return [
      { label: 'Auto', checked: own === undefined, onClick: () => setNew(null) },
      { label: 'No limit', checked: own === 0, onClick: () => setNew(0) },
      ...numbers.sort((a, b) => a - b).map((n) => ({ label: String(n), checked: own === n, onClick: () => setNew(n) })),
    ]
  }
  const row = (label: string, value: string, items: () => MenuItem[], id: string) => (
    <PaperRow label={label} value={value} testid={`card-option-${id}`} onClick={(el) => openMenu(el, items(), label)}>
      <ChevronsUpDown size={14} aria-hidden />
    </PaperRow>
  )
  return (
    <PaperSheet open onClose={onClose} title="Study options" width={440} testid="card-options-sheet">
      <PaperGroup title={deck === '*' ? 'Today’s cards' : deck} note="Fill-in-the-blank and picture cards stay question first. Cards that aren’t due are practice: their dates don’t change.">
        {row('Order', name(ORDER, c.order), () => list(ORDER, 'order'), 'order')}
        {row('Cards each time', c.count ? String(c.count) : 'All', counts, 'count')}
        {deck !== '*' && row('New cards a day', own === undefined ? (info ? `Auto (${info.perDay})` : 'Auto') : own ? String(own) : 'No limit', news, 'new')}
        {row('Show first', name(SHOW, c.show), () => list(SHOW, 'show'), 'show')}
        {row('Which cards', name(WHICH, c.which), () => list(WHICH, 'which'), 'which')}
      </PaperGroup>
      <PaperGroup>
        <PaperRow
          label="Reset to normal"
          testid="card-options-reset"
          onClick={() => {
            void setStudyOptions(deck, null)
            if (deck !== '*') void setNewPerDay(deck, null)
            const { [deck]: _old, ...rest } = settings.newCardsPerDay ?? {}
            onChange?.(choiceOf(), rest)
          }}
        />
      </PaperGroup>
    </PaperSheet>
  )
}
