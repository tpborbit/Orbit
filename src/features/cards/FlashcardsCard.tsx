import { useEffect, useMemo, useState } from 'react'
import { useLiveQuery } from 'dexie-react-hooks'
import { Check, Layers, ListChecks, Play, Plus, Share, Trash2, X } from 'lucide-react'
import { db } from '../../db/db'
import type { CardCover, Flashcard } from '../../db/types'
import { GlassButton, GlassDialog, GlassPanel } from '../../components/glass'
import { toast } from '../../components/glass/toast'
import { cx, toDateKey } from '../../lib/util'
import { useCardsImport } from './CardsImportDialog'
import { addCards, deckSummary, deleteCard, deleteDeck, GRADES, makeQuiz, parseCards, previewDays, rateCard, studyOrder, type Grade } from './cards'

const gap = (d: number) => (d <= 0 ? 'now' : d < 14 ? `${d}d` : d < 60 ? `${Math.round(d / 7)}w` : d < 365 ? `${Math.round(d / 30)}mo` : '1y')

/** Today's flashcards: decks with how many are due, Study, and New deck (iPad: ShellCards.swift) */
export function FlashcardsCard() {
  const cards = useLiveQuery(() => db.cards.toArray(), []) ?? []
  const decks = deckSummary(cards)
  const [adding, setAdding] = useState<string | null>(null)
  const [studying, setStudying] = useState<string | null>(null)
  const [viewing, setViewing] = useState<string | null>(null)
  const [quiz, setQuiz] = useState<string | null>(null)
  const due = decks.reduce((n, d) => n + d.due, 0)
  const today = toDateKey()
  const studied = cards.filter((c) => c.reviewedOn === today).length
  const ring = studied + due ? studied / (studied + due) : 0
  const minutes = due ? Math.max(1, Math.ceil((due * 15) / 60)) : 0
  return (
    <div data-testid="flashcards-card">
      {decks.length ? (
        <>
          <GlassPanel className="mb-3 flex items-center gap-3 p-3" data-testid="cards-study-now">
            <Ring value={ring} />
            <div className="min-w-0 flex-1">
              <div className="text-[15px] font-bold">{due ? `${due} card${due === 1 ? '' : 's'} to review today` : 'All caught up for today'}</div>
              <div className="text-[12px] text-[var(--text-2)]">
                {due ? `About ${minutes} minute${minutes === 1 ? '' : 's'} · from ${decks.filter((d) => d.due).length} deck${decks.filter((d) => d.due).length === 1 ? '' : 's'}` : `${studied} studied today`}
              </div>
            </div>
            <GlassButton variant="primary" icon={<Play size={14} />} disabled={!due} onClick={() => setStudying('*')} data-testid="cards-study-all">
              Study now
            </GlassButton>
          </GlassPanel>
          <div className="flex gap-4 overflow-x-auto pt-2 pb-3 pl-1" data-testid="deck-stacks">
            {decks.map((d) => (
              <DeckStack key={d.deck} name={d.deck} total={d.total} due={d.due} learnt={d.total ? d.learnt / d.total : 0} onOpen={() => (d.due ? setStudying(d.deck) : setViewing(d.deck))} onMore={() => setViewing(d.deck)} />
            ))}
            <button
              className="flex h-[112px] w-[150px] flex-none flex-col items-center justify-center gap-1 rounded-[12px] border-[1.5px] border-dashed border-[var(--separator)] text-[12px] text-[var(--text-2)]"
              onClick={() => setAdding('')}
              data-testid="deck-new"
            >
              <Plus size={22} /> New deck
            </button>
          </div>
        </>
      ) : (
        <FirstDeck onImport={() => useCardsImport.getState().show()} />
      )}
      {adding !== null && <AddCardsDialog deck={adding} onClose={() => setAdding(null)} />}
      {studying && <StudyDialog deck={studying} cards={cards} onClose={() => setStudying(null)} />}
      {viewing && <DeckDialog deck={viewing} cards={cards} onAdd={() => (setAdding(viewing), setViewing(null))} onQuiz={() => (setQuiz(viewing), setViewing(null))} onClose={() => setViewing(null)} />}
      {quiz && <QuizDialog deck={quiz} cards={cards} onClose={() => setQuiz(null)} />}
    </div>
  )
}

/** how much of today's review is done */
function Ring({ value }: { value: number }) {
  const pct = Math.round(value * 100)
  return (
    <span className="flex h-[46px] w-[46px] flex-none items-center justify-center rounded-full" style={{ background: `conic-gradient(var(--accent) 0 ${pct}%, var(--hover) ${pct}% 100%)` }}>
      <span className="flex h-[36px] w-[36px] items-center justify-center rounded-full bg-[var(--surface,var(--bg))] text-[11px] font-bold">{pct}%</span>
    </span>
  )
}

/** a deck drawn as a little stack of cards: name, cards, learnt bar, a red badge when cards are due */
function DeckStack({ name, total, due, learnt, onOpen, onMore }: { name: string; total: number; due: number; learnt: number; onOpen: () => void; onMore: () => void }) {
  return (
    <button className="relative h-[112px] w-[150px] flex-none text-left" onClick={onOpen} onContextMenu={(e) => (e.preventDefault(), onMore())} data-testid="deck-stack" aria-label={`${name}: ${total} cards${due ? `, ${due} due` : ''}`}>
      <span className="absolute inset-0 -translate-x-1 translate-y-1 -rotate-[4deg] rounded-[12px] border border-[var(--separator)] bg-[var(--hover)]" />
      <span className="absolute inset-0 translate-x-1 translate-y-0.5 rotate-[3deg] rounded-[12px] border border-[var(--separator)] bg-[var(--hover)]" />
      <span className="glass absolute inset-0 rounded-[12px] border border-[var(--separator)] p-3 shadow-sm">
        <span className="line-clamp-2 block text-[13px] leading-snug font-semibold">{name}</span>
        <span className="absolute right-3 bottom-[30px] left-3 h-1 rounded-full bg-[var(--hover)]">
          <span className="block h-full rounded-full bg-[var(--accent)]" style={{ width: `${Math.round(learnt * 100)}%` }} />
        </span>
        <span className="absolute bottom-2.5 left-3 text-[11px] text-[var(--text-2)]">
          {total} card{total === 1 ? '' : 's'}
        </span>
        {due > 0 && <span className="absolute right-2.5 bottom-2 rounded-full bg-[var(--danger)] px-2 py-0.5 text-[11px] font-bold text-white">{due}</span>}
      </span>
      <span
        role="button"
        tabIndex={0}
        aria-label={`${name}: more`}
        className="absolute top-1.5 right-1.5 z-10 rounded-full px-1.5 text-[14px] leading-none text-[var(--text-2)] hover:bg-[var(--hover)]"
        onClick={(e) => (e.stopPropagation(), onMore())}
      >
        ⋯
      </span>
    </button>
  )
}

/** no decks yet: a sample card that flips, and the first deck typed right here */
function FirstDeck({ onImport }: { onImport: () => void }) {
  const [flipped, setFlipped] = useState(false)
  const [text, setText] = useState('')
  const make = async () => {
    const r = await import('./importFile').then((m) => m.makeDeckFromLines(text))
    if (!r.added) return toast('Write each card as “front :: back”', 'error')
    setText('')
    toast(`“${r.deck}”: ${r.added} card${r.added === 1 ? '' : 's'}`, 'success')
  }
  return (
    <GlassPanel className="flex flex-wrap items-center gap-5 p-4" data-testid="cards-first">
      <button className="relative h-[90px] w-[120px] flex-none text-left" onClick={() => setFlipped((f) => !f)} aria-label="Sample card: tap to flip">
        <span className="absolute inset-0 -translate-x-1 translate-y-1 -rotate-[4deg] rounded-[12px] border border-[var(--separator)] bg-[var(--hover)]" />
        <span className="glass absolute inset-0 rounded-[12px] border border-[var(--separator)] p-3">
          <span className="block text-[13px] font-semibold">{flipped ? 'muscarinic antagonist' : 'Atropine'}</span>
          <span className="absolute bottom-2 left-3 text-[11px] text-[var(--text-2)]">{flipped ? 'tap to flip back' : 'tap to flip'}</span>
        </span>
      </button>
      <div className="min-w-[220px] flex-1">
        <div className="mb-1.5 text-[15px] font-bold">Make your first deck</div>
        <textarea
          className="field mb-2 min-h-[40px] w-full py-2"
          rows={Math.min(5, Math.max(1, text.split('\n').length))}
          placeholder="Atropine :: muscarinic antagonist"
          value={text}
          onChange={(e) => setText(e.target.value)}
          aria-label="Cards, one per line: front :: back"
          data-testid="cards-first-input"
        />
        <div className="flex gap-2">
          <GlassButton variant="primary" onClick={make} disabled={!text.trim()} data-testid="cards-first-make">
            Make deck
          </GlassButton>
          <GlassButton variant="glass" onClick={onImport}>
            Import Anki…
          </GlassButton>
        </div>
      </div>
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

export function StudyDialog({ deck, cards, onClose }: { deck: string; cards: Flashcard[]; onClose: () => void }) {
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
    <GlassDialog open onClose={onClose} title={deck === '*' ? 'Today’s cards' : deck}>
      <div className="mb-3 h-1.5 overflow-hidden rounded-full bg-[var(--hover)]">
        <div className="h-full bg-[var(--accent)] transition-all" style={{ width: `${(done / Math.max(1, start.length)) * 100}%` }} />
      </div>
      {card ? (
        <>
          <button className="glass flex min-h-[240px] w-full flex-col items-center justify-center gap-4 rounded-[20px] p-6 text-center" onClick={() => setShown(true)} data-testid="flashcard">
            <span className="text-[24px] font-semibold whitespace-pre-line">{card.front}</span>
            <CardPictures ids={card.frontImages} cover={card.cover} shown={shown} />
            {shown && (
              <>
                <span className="h-px w-2/3 bg-[var(--separator)]" />
                <span className="text-[20px] whitespace-pre-line text-[var(--accent-text)]" data-testid="flashcard-back">
                  {card.back}
                </span>
                <CardPictures ids={card.backImages} />
                <CardSounds ids={card.audio} />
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

/** Quiz: the deck as multiple-choice questions; a card you get wrong comes back in today's study (iPad: ShellCardQuiz) */
function QuizDialog({ deck, cards, onClose }: { deck: string; cards: Flashcard[]; onClose: () => void }) {
  const [round, setRound] = useState(0)
  const questions = useMemo(() => makeQuiz(cards.filter((c) => c.deck === deck)),
    // eslint-disable-next-line react-hooks/exhaustive-deps
    [deck, round])
  const [at, setAt] = useState(0)
  const [picked, setPicked] = useState<number | null>(null)
  const [right, setRight] = useState(0)
  const [missed, setMissed] = useState(0)
  const q = questions[at]
  const asked = q && cards.find((c) => c.id === q.id)
  const choose = (i: number) => {
    if (!q || picked !== null) return
    setPicked(i)
    if (i === q.answer) setRight((n) => n + 1)
    else {
      setMissed((n) => n + 1)
      void rateCard(q.id, 0)
    }
  }
  const advance = () => {
    if (picked === null) return
    setPicked(null)
    setAt((n) => n + 1)
  }
  useEffect(() => {
    const key = (e: KeyboardEvent) => {
      if (['1', '2', '3', '4'].includes(e.key)) choose(Number(e.key) - 1)
      else if (e.key === 'Enter' || e.key === ' ') {
        e.preventDefault()
        advance()
      }
    }
    window.addEventListener('keydown', key)
    return () => window.removeEventListener('keydown', key)
  })
  const pct = Math.round((right / Math.max(1, questions.length)) * 100)
  return (
    <GlassDialog open onClose={onClose} title={`Quiz · ${deck}`}>
      {!questions.length ? (
        <p className="py-6 text-center text-[15px] text-[var(--text-2)]">A quiz needs at least 4 cards with different answers in this deck.</p>
      ) : q ? (
        <div data-testid="quiz">
          <div className="mb-3 h-1.5 overflow-hidden rounded-full bg-[var(--hover)]">
            <div className="h-full bg-[var(--accent)] transition-all" style={{ width: `${(at / questions.length) * 100}%` }} />
          </div>
          <div className="glass mb-3 flex min-h-[120px] items-center justify-center rounded-[20px] p-5 text-center text-[21px] font-semibold" data-testid="quiz-front">
            <span className="flex flex-col items-center gap-3">
              {q.front}
              <CardPictures ids={asked?.frontImages} cover={asked?.cover} shown={picked !== null} />
            </span>
          </div>
          <div className="flex flex-col gap-2">
            {q.options.map((o, i) => {
              const state = picked === null ? '' : i === q.answer ? 'right' : i === picked ? 'wrong' : 'dim'
              return (
                <button
                  key={i}
                  onClick={() => choose(i)}
                  data-testid={`quiz-option-${i}`}
                  className={cx(
                    'flex items-center gap-2 rounded-[12px] border px-4 py-3 text-left text-[15px] font-medium transition-colors',
                    state === 'right' ? 'border-[#2f9e44] bg-[#2f9e44]/15' : state === 'wrong' ? 'border-[#e5484d] bg-[#e5484d]/12' : 'border-[var(--separator)] bg-[var(--field)]',
                    state === 'dim' && 'opacity-50',
                  )}
                >
                  <span className="text-[13px] text-[var(--text-3)]">{i + 1}</span>
                  <span className="min-w-0 flex-1 break-words">{o}</span>
                  {state === 'right' && <Check size={16} className="text-[#2f9e44]" />}
                  {state === 'wrong' && <X size={16} className="text-[#e5484d]" />}
                </button>
              )
            })}
          </div>
          {picked !== null && (
            <GlassButton variant="primary" className="mt-3 w-full" onClick={advance} data-testid="quiz-next">
              {at + 1 < questions.length ? 'Next' : 'See score'}
            </GlassButton>
          )}
          <p className="mt-2 text-center text-[12px] text-[var(--text-2)]">
            {at + 1} of {questions.length} · 1–4 answer, Enter goes on
          </p>
        </div>
      ) : (
        <div className="py-8 text-center" data-testid="quiz-score">
          <div className="text-[40px]">{pct >= 80 ? '🎉' : pct >= 50 ? '👍' : '📚'}</div>
          <div className="mt-2 text-[18px] font-semibold">
            {right} of {questions.length} right · {pct}%
          </div>
          {missed > 0 && <p className="mt-1 text-[14px] text-[var(--text-2)]">The {missed} you missed come back in today’s study.</p>}
          <div className="mt-4 flex justify-center gap-2">
            <GlassButton variant="glass" onClick={() => (setRound((r) => r + 1), setAt(0), setRight(0), setMissed(0), setPicked(null))}>
              Quiz again
            </GlassButton>
            <GlassButton variant="primary" onClick={onClose}>
              Done
            </GlassButton>
          </div>
        </div>
      )}
    </GlassDialog>
  )
}

function DeckDialog({ deck, cards, onAdd, onQuiz, onClose }: { deck: string; cards: Flashcard[]; onAdd: () => void; onQuiz: () => void; onClose: () => void }) {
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
          <GlassButton
            variant="glass"
            icon={<Share size={15} />}
            onClick={async () => {
              // one "front :: back" per line: a classmate pastes it into New deck
              const text = [...list].sort((a, b) => (a.createdAt < b.createdAt ? -1 : 1)).map((c) => `${c.front.replace(/\n/g, ' ')} :: ${c.back.replace(/\n/g, ' ')}`).join('\n')
              try {
                if (navigator.share) await navigator.share({ title: deck, text })
                else {
                  await navigator.clipboard.writeText(text)
                  toast('Cards copied · paste them into New deck', 'success')
                }
              } catch {
                /* share sheet closed */
              }
            }}
          >
            Share
          </GlassButton>
          <GlassButton
            variant="glass"
            onClick={async () => {
              // an Anki deck (.apkg), for classmates who use Anki
              try {
                const f = await import('./anki').then((m) => m.exportAnkiDeck(deck))
                const { downloadBlob } = await import('../../lib/util')
                downloadBlob(f, f.name)
              } catch (e) {
                toast(`Couldn’t export: ${e instanceof Error ? e.message : String(e)}`, 'error')
              }
            }}
            data-testid="deck-export-anki"
          >
            Export as Anki
          </GlassButton>
          {list.length >= 4 && (
            <GlassButton variant="glass" icon={<ListChecks size={15} />} onClick={onQuiz} data-testid="deck-quiz">
              Quiz
            </GlassButton>
          )}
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
function CardSounds({ ids }: { ids?: string[] }) {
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
