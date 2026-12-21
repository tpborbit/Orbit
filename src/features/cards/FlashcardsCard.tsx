import { useEffect, useMemo, useState } from 'react'
import { useLiveQuery } from 'dexie-react-hooks'
import { Layers, Play, Plus, Trash2 } from 'lucide-react'
import { db } from '../../db/db'
import type { Flashcard } from '../../db/types'
import { GlassButton, GlassDialog, GlassPanel } from '../../components/glass'
import { toast } from '../../components/glass/toast'
import { cx, toDateKey } from '../../lib/util'
import { addCards, deckSummary, deleteCard, deleteDeck, GRADES, parseCards, previewDays, rateCard, studyOrder, type Grade } from './cards'

const gap = (d: number) => (d <= 0 ? 'now' : d < 14 ? `${d}d` : d < 60 ? `${Math.round(d / 7)}w` : d < 365 ? `${Math.round(d / 30)}mo` : '1y')

/** Today's flashcards: decks with how many are due, Study, and New deck (iPad: ShellCards.swift) */
export function FlashcardsCard() {
  const cards = useLiveQuery(() => db.cards.toArray(), []) ?? []
  const decks = deckSummary(cards)
  const [adding, setAdding] = useState<string | null>(null)
  const [studying, setStudying] = useState<string | null>(null)
  const [viewing, setViewing] = useState<string | null>(null)
  const due = decks.reduce((n, d) => n + d.due, 0)
  const today = toDateKey()
  const studied = cards.filter((c) => c.reviewedOn === today).length
  return (
    <GlassPanel className="p-3" data-testid="flashcards-card">
      {decks.length ? (
        <>
          <div className="mb-2 px-1 text-[14px] font-medium">{due ? `${due} card${due === 1 ? '' : 's'} to review today` : 'All caught up — nothing to review today'}
            {studied ? ` · ${studied} studied` : ''}
          </div>
          {decks.slice(0, 6).map((d) => (
            <div key={d.deck} className="flex items-center gap-3 rounded-[12px] px-1 py-2">
              <button className="flex min-w-0 flex-1 items-center gap-3 text-left" onClick={() => setViewing(d.deck)}>
                <Layers size={20} className="shrink-0 text-[var(--accent-text)]" />
                <span className="min-w-0">
                  <span className="block truncate text-[15px] font-semibold">{d.deck}</span>
                  <span className={cx('block text-[12px]', d.due ? 'text-[var(--accent-text)]' : 'text-[var(--text-2)]')}>
                    {d.due ? `${d.due} due · ` : ''}
                    {d.total} card{d.total === 1 ? '' : 's'}
                    {d.learnt ? ` · ${d.learnt} learnt` : ''}
                  </span>
                </span>
              </button>
              <GlassButton variant={d.due ? 'primary' : 'glass'} disabled={!d.due} icon={<Play size={14} />} onClick={() => setStudying(d.deck)}>
                {d.due ? 'Study' : 'Done'}
              </GlassButton>
            </div>
          ))}
          <button className="mt-1 flex items-center gap-1.5 px-1 text-[13px] font-semibold text-[var(--accent-text)]" onClick={() => setAdding('')}>
            <Plus size={14} /> New deck
          </button>
        </>
      ) : (
        <div className="flex flex-wrap items-center gap-3 px-1 py-2">
          <span className="flex-1 text-[14px] text-[var(--text-2)]">Learn terms, drugs and definitions with flashcards that come back just before you’d forget them. Paste one per line: “Atropine :: muscarinic antagonist”.</span>
          <GlassButton variant="primary" icon={<Plus size={16} />} onClick={() => setAdding('')}>
            New deck
          </GlassButton>
        </div>
      )}
      {adding !== null && <AddCardsDialog deck={adding} onClose={() => setAdding(null)} />}
      {studying && <StudyDialog deck={studying} cards={cards} onClose={() => setStudying(null)} />}
      {viewing && <DeckDialog deck={viewing} cards={cards} onAdd={() => (setAdding(viewing), setViewing(null))} onClose={() => setViewing(null)} />}
    </GlassPanel>
  )
}

/** Focus, on a break: review due flashcards while you rest */
export function BreakCards() {
  const cards = useLiveQuery(() => db.cards.toArray(), []) ?? []
  const [studying, setStudying] = useState<string | null>(null)
  const decks = deckSummary(cards)
  const first = decks.find((d) => d.due > 0)
  const due = decks.reduce((n, d) => n + d.due, 0)
  if (!first && !studying) return null
  return (
    <GlassPanel className="flex flex-wrap items-center gap-3 p-4" data-testid="break-cards">
      <span className="min-w-0 flex-1 text-[14px] text-[var(--text-2)]">
        <b className="text-[var(--text)]">Use your break.</b> {due} flashcard{due === 1 ? '' : 's'} due — a quick review while you rest helps them stick.
      </span>
      {first && (
        <GlassButton variant="primary" icon={<Layers size={15} />} onClick={() => setStudying(first.deck)}>
          Review {first.deck}
        </GlassButton>
      )}
      {studying && <StudyDialog deck={studying} cards={cards} onClose={() => setStudying(null)} />}
    </GlassPanel>
  )
}

function AddCardsDialog({ deck, onClose }: { deck: string; onClose: () => void }) {
  const [name, setName] = useState(deck)
  const [text, setText] = useState('')
  const parsed = parseCards(text)
  return (
    <GlassDialog
      open
      onClose={onClose}
      title={deck ? `Add cards · ${deck}` : 'New deck'}
      footer={
        <>
          <GlassButton variant="ghost" onClick={onClose}>
            Cancel
          </GlassButton>
          <GlassButton
            variant="primary"
            disabled={!parsed.length || !name.trim()}
            onClick={async () => {
              const n = await addCards(name, parsed)
              toast(`Added ${n} card${n === 1 ? '' : 's'}`)
              onClose()
            }}
          >
            {parsed.length ? `Add ${parsed.length}` : 'Add'}
          </GlassButton>
        </>
      }
    >
      {!deck && <input className="field mb-3 h-10 w-full" placeholder="Deck name, like “Pharmacology L14”" value={name} onChange={(e) => setName(e.target.value)} aria-label="Deck name" autoFocus />}
      <textarea className="field min-h-[220px] w-full p-3 text-[15px]" placeholder={'Atropine :: muscarinic antagonist\nยาลดไข้ – พาราเซตามอล'} value={text} onChange={(e) => setText(e.target.value)} aria-label="Cards, one per line" autoFocus={!!deck} />
      <p className="mt-2 text-[13px] text-[var(--text-2)]">{parsed.length ? `${parsed.length} card${parsed.length === 1 ? '' : 's'} ready.` : 'One card per line: the question, “::” (or a dash or “=”), then the answer.'}</p>
    </GlassDialog>
  )
}

function StudyDialog({ deck, cards, onClose }: { deck: string; cards: Flashcard[]; onClose: () => void }) {
  // the due cards when the session started: reviews first, new ones after
  const start = useMemo(() => studyOrder(cards, deck),
    // eslint-disable-next-line react-hooks/exhaustive-deps
    [deck])
  const [queue, setQueue] = useState(start)
  const [shown, setShown] = useState(false)
  const [done, setDone] = useState(0)
  const card = queue[0]
  const answer = (g: Grade) => {
    if (!card || !shown) return
    // the next card at once; the answer is saved behind it (a quick second key never grades this card twice)
    void rateCard(card.id, g)
    setShown(false)
    setQueue((q) => (g === 0 ? [...q.slice(1), { ...q[0], reps: 0, interval: 0 }] : q.slice(1)))
    if (g !== 0) setDone((n) => n + 1)
  }
  useEffect(() => {
    const key = (e: KeyboardEvent) => {
      if (e.key === ' ') {
        e.preventDefault()
        if (shown) answer(2)
        else setShown(true)
      } else if (shown && ['1', '2', '3', '4'].includes(e.key)) answer((Number(e.key) - 1) as Grade)
    }
    window.addEventListener('keydown', key)
    return () => window.removeEventListener('keydown', key)
  })
  const next = card ? previewDays(card) : []
  return (
    <GlassDialog open onClose={onClose} title={deck}>
      <div className="mb-3 h-1.5 overflow-hidden rounded-full bg-[var(--hover)]">
        <div className="h-full bg-[var(--accent)] transition-all" style={{ width: `${(done / Math.max(1, start.length)) * 100}%` }} />
      </div>
      {card ? (
        <>
          <button className="glass flex min-h-[240px] w-full flex-col items-center justify-center gap-4 rounded-[20px] p-6 text-center" onClick={() => setShown(true)} data-testid="flashcard">
            <span className="text-[24px] font-semibold">{card.front}</span>
            {shown && (
              <>
                <span className="h-px w-2/3 bg-[var(--separator)]" />
                <span className="text-[20px] text-[var(--accent-text)]" data-testid="flashcard-back">
                  {card.back}
                </span>
              </>
            )}
          </button>
          <div className="mt-3">
            {shown ? (
              <div className="grid grid-cols-4 gap-2">
                {GRADES.map((g, i) => (
                  <GlassButton key={g} variant="glass" onClick={() => answer(i as Grade)} className="h-auto py-2" aria-label={`${g}, back in ${gap(next[i] ?? 1)}`}>
                    <span className="flex flex-col items-center leading-tight" style={{ color: ['#e5484d', '#e08a00', '#2f9e44', 'var(--accent-text)'][i] }}>
                      <span className="text-[15px] font-semibold">{g}</span>
                      <span className="text-[12px] opacity-75">{gap(next[i] ?? 1)}</span>
                    </span>
                  </GlassButton>
                ))}
              </div>
            ) : (
              <GlassButton variant="primary" className="w-full" onClick={() => setShown(true)}>
                Show answer
              </GlassButton>
            )}
          </div>
          <p className="mt-2 text-center text-[12px] text-[var(--text-2)]">
            {Math.min(done + 1, start.length)} of {start.length} · space shows the answer, 1–4 answer
          </p>
        </>
      ) : (
        <div className="py-10 text-center">
          <div className="text-[44px]">🎉</div>
          <div className="mt-2 text-[17px] font-semibold">
            {start.length} card{start.length === 1 ? '' : 's'} reviewed. They’ll come back when it’s time.
          </div>
          <GlassButton variant="primary" className="mt-4" onClick={onClose}>
            Done
          </GlassButton>
        </div>
      )}
    </GlassDialog>
  )
}

function DeckDialog({ deck, cards, onAdd, onClose }: { deck: string; cards: Flashcard[]; onAdd: () => void; onClose: () => void }) {
  const list = cards.filter((c) => c.deck === deck).sort((a, b) => a.front.localeCompare(b.front))
  return (
    <GlassDialog
      open
      onClose={onClose}
      title={deck}
      footer={
        <>
          <GlassButton
            variant="ghost"
            icon={<Trash2 size={15} />}
            onClick={async () => {
              if (!confirm(`Delete “${deck}” and its ${list.length} cards?`)) return
              await deleteDeck(deck)
              onClose()
            }}
          >
            Delete deck
          </GlassButton>
          <GlassButton variant="primary" icon={<Plus size={15} />} onClick={onAdd}>
            Add cards
          </GlassButton>
        </>
      }
    >
      <div className="max-h-[60vh] overflow-auto">
        {list.map((c) => (
          <div key={c.id} className="flex items-start gap-2 border-b border-[var(--separator)] py-2">
            <div className="min-w-0 flex-1">
              <div className="text-[14px] font-semibold">{c.front}</div>
              <div className="text-[13px] text-[var(--text-2)]">{c.back}</div>
            </div>
            <button aria-label="Delete card" className="p-1 text-[var(--text-3)]" onClick={() => void deleteCard(c.id)}>
              <Trash2 size={14} />
            </button>
          </div>
        ))}
      </div>
    </GlassDialog>
  )
}
