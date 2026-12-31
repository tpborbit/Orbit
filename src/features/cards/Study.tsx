/* Studying a deck (iPad: ShellCardStudy): the question; Show answer; then Again / Hard / Good / Easy, which sets when
 * the card comes back. Undo takes back the last answer, Skip puts a card at the end. At the end: how it went, the
 * forgotten ones to practise (practice changes no dates) and more new cards. */
import { useEffect, useMemo, useRef, useState } from 'react'
import { createPortal } from 'react-dom'
import { useNavigate } from 'react-router-dom'
import { useLiveQuery } from 'dexie-react-hooks'
import { ArrowRightToLine, BookOpen, Maximize2, Minimize2, SlidersHorizontal, Undo2, X } from 'lucide-react'
import { db } from '../../db/db'
import type { Flashcard } from '../../db/types'
import { useBackClose } from '../../app/paper'
import { useSettings } from '../../stores/settings'
import { toDateKey } from '../../lib/util'
import { previewDays, rateCard, unrateCard, type Grade } from './cards'
import { neverStudied } from './pace'
import { cardsInfo } from './summary'
import { cardGap, cardPool, cardSession, choiceOf, clozeParts, ordered, sides, type Choice } from './session'
import { CardPictures, CardSounds } from './pictures'
import { OptionsSheet } from './Options'
import { focusStreak } from './streak'
import './cards.css'

interface Props {
  /** a deck, or "*" for Today's cards of several */
  deck: string
  cards?: Flashcard[]
  onClose: () => void
  /** this time only: every card / the new ones waiting too / you see the answer and say the question */
  all?: boolean
  more?: boolean
  answerFirst?: boolean
}

/** waits for the cards, then studies them */
export function StudyDialog(props: Props) {
  const cards = useLiveQuery(() => db.cards.toArray(), [])
  if (!cards) return null
  return createPortal(<Sitting {...props} cards={cards} />, document.body)
}

interface Step {
  queue: Flashcard[]
  reviewed: number
  forgot: string[]
  revealed: boolean
  rated: string | null
  total: number
  answered: string[]
}

function Sitting({ deck, cards, onClose, all, more, answerFirst }: Props & { cards: Flashcard[] }) {
  const nav = useNavigate()
  const settings = useSettings()
  const [seed, setSeed] = useState(() => Math.floor(Math.random() * 0xffffffff))
  // the deck whose options these are
  const key = deck
  const [choice, setChoice] = useState<Choice>(() => {
    const c = choiceOf(settings.cardStudy?.[key])
    if (all) [c.which, c.count] = ['all', 0]
    if (more) c.which = 'due'
    if (answerFirst) c.show = 'back'
    return c
  })
  const decksNow = () => cardsInfo(cards, [], new Date(), settings.newCardsPerDay).decks
  const [start] = useState(() => cardSession(cards, decksNow(), key, choice, !!more, seed))
  const [queue, setQueue] = useState(start)
  const [total, setTotal] = useState(start.length)
  const [reviewed, setReviewed] = useState(0)
  const [forgot, setForgot] = useState<string[]>([])
  const [answered, setAnswered] = useState<string[]>([])
  const [revealed, setRevealed] = useState(false)
  const [practice, setPractice] = useState(false)
  const [history, setHistory] = useState<Step[]>([])
  const [options, setOptions] = useState(false)
  const [full, setFull] = useState(() => localStorage.getItem('orbit-card-full') === 'true')
  const spent = useRef(0)
  const shownAt = useRef(Date.now())
  useBackClose(true, onClose)

  const card = queue[0]
  const today = toDateKey()
  // not due yet (All cards, Only hard ones) or a second look: answering changes no dates
  const justPractice = !!card && (practice || (card.due > today && !forgot.includes(card.id)))
  const s = card ? sides(card, choice.show, seed) : null

  useEffect(() => {
    shownAt.current = Date.now()
  }, [card?.id, total])

  const remember = (rated: string | null) => {
    spent.current += Math.min(60_000, Date.now() - shownAt.current)
    setHistory((h) => [...h.slice(-49), { queue, reviewed, forgot, revealed, rated, total, answered }])
  }
  const grade = (g: Grade) => {
    if (!card || !revealed) return
    remember(justPractice ? null : card.id)
    if (!justPractice) void rateCard(card.id, g)
    const rest = queue.slice(1)
    if (g === 0) {
      if (!forgot.includes(card.id)) setForgot([...forgot, card.id])
      // forgotten: again at the end of this session, as a new card (kept "due": not practice)
      setQueue([...rest, { ...card, reps: 0, interval: 0, due: today }])
    } else {
      setReviewed(reviewed + 1)
      setAnswered([...answered, card.id])
      setQueue(rest)
    }
    setRevealed(false)
  }
  const skip = () => {
    if (queue.length < 2) return
    remember(null)
    setQueue([...queue.slice(1), queue[0]])
    setRevealed(false)
  }
  const undo = () => {
    const step = history[history.length - 1]
    if (!step) return
    if (step.rated) void unrateCard(step.rated)
    setHistory(history.slice(0, -1))
    setQueue(step.queue)
    setReviewed(step.reviewed)
    setForgot(step.forgot)
    setTotal(step.total)
    setAnswered(step.answered)
    // you had seen the answer: straight back to the buttons
    setRevealed(step.revealed)
  }

  /** a change applies at once; what has been answered stays answered */
  const apply = (next: Choice, perDay?: Record<string, number>) => {
    const sameCards = next.which === choice.which && next.order === choice.order && next.count === choice.count && !perDay
    setChoice(next)
    if (sameCards || practice) return
    const decks = cardsInfo(cards, [], new Date(), perDay ?? settings.newCardsPerDay).decks
    const pool = cardPool(cards, decks, key, next.which, !!more)
    const head = card && pool.some((c) => c.id === card.id) ? [card] : []
    const back = queue.filter((c) => forgot.includes(c.id) && c.id !== head[0]?.id)
    let fresh = ordered(pool.filter((c) => c.id !== head[0]?.id && !answered.includes(c.id) && !forgot.includes(c.id)), next.order, seed)
    if (next.count > 0) fresh = fresh.slice(0, Math.max(0, next.count - reviewed - back.length - head.length))
    const q = [...head, ...fresh, ...back]
    setQueue(q)
    setTotal(reviewed + q.length)
    if (q[0]?.id !== card?.id) setRevealed(false)
  }

  /** another round: the forgotten ones to practise, or more new cards */
  const again = (list: Flashcard[], isPractice: boolean) => {
    if (!list.length) return
    setPractice(isPractice)
    setQueue(list)
    setTotal(list.length)
    setReviewed(0)
    setForgot([])
    setAnswered([])
    setHistory([])
    setRevealed(false)
    setSeed(Math.floor(Math.random() * 0xffffffff))
    spent.current = 0
  }

  const toggleFull = () => {
    localStorage.setItem('orbit-card-full', String(!full))
    setFull(!full)
  }

  useEffect(() => {
    if (options) return
    const onKey = (e: KeyboardEvent) => {
      if (e.key === ' ') {
        e.preventDefault()
        if (revealed) grade(2)
        else if (card) setRevealed(true)
      } else if (revealed && ['1', '2', '3', '4'].includes(e.key)) {
        const n = Number(e.key)
        if (!justPractice) grade((n - 1) as Grade)
        else if (n <= 2) grade(n === 1 ? 0 : 2)
      } else if (e.key === 'z' && (e.metaKey || e.ctrlKey)) undo()
      else if (e.key === 's') skip()
      else if (e.key === 'Escape') (full ? toggleFull : onClose)()
    }
    window.addEventListener('keydown', onKey)
    return () => window.removeEventListener('keydown', onKey)
  })

  // the page it was made from, wherever it is now
  const source = useLiveQuery(async () => {
    if (!card?.pageId) return null
    let doc = card.documentId ? await db.documents.get(card.documentId) : undefined
    if (!doc?.pages.some((p) => p.id === card.pageId)) doc = await db.documents.filter((d) => d.pages.some((p) => p.id === card.pageId)).first()
    return doc ? { id: doc.id, title: doc.title, page: doc.pages.findIndex((p) => p.id === card.pageId) + 1 } : undefined
  }, [card?.id])

  const size = (text: string, sizes: [number, number, number, number], at: [number, number]) => (!full ? sizes[0] : text.length < at[0] ? sizes[1] : text.length < at[1] ? sizes[2] : sizes[3])
  const next = card ? previewDays(card) : []
  const side = choice.show === 'back' ? ' · answer first' : choice.show === 'mixed' ? ' · mixed' : ''
  const title = deck === '*' ? 'Today’s cards' : deck
  const done = total ? reviewed / total : 1

  return (
    <div className={full ? 'cs-scrim cs-full' : 'cs-scrim'} onPointerDown={(e) => e.target === e.currentTarget && onClose()}>
      <div className="cs-box" role="dialog" aria-modal="true" aria-label={title} data-testid="card-study">
        <div className="cs-top">
          <h2>{title + side}</h2>
          <span className="cs-count" data-testid="card-counter">
            {card ? `${Math.min(reviewed + 1, total)} of ${total}` : total ? `${total} of ${total}` : ''}
          </span>
          <button type="button" className="cs-icon" aria-label="Study options" onClick={() => setOptions(true)} data-testid="card-options">
            <SlidersHorizontal size={19} />
          </button>
          <button type="button" className="cs-icon" aria-label={full ? 'Leave full screen' : 'Full screen'} onClick={toggleFull} data-testid="card-full">
            {full ? <Minimize2 size={19} /> : <Maximize2 size={19} />}
          </button>
          <button type="button" className="cs-icon" aria-label="Close" onClick={onClose}>
            <X size={22} />
          </button>
        </div>
        <div className="cs-bar">
          <span style={{ width: `${(card ? done : 1) * 100}%` }} />
        </div>
        {card && s ? (
          <>
            <div className="cs-panel" onClick={() => setRevealed(true)} data-testid="flashcard">
              <div className="cs-inner">
                <div className="cs-front" style={{ fontSize: size(s.ask, [26, 40, 30, 24], [120, 300]) }} data-testid="flashcard-front">
                  {clozeParts(s.ask).map((p, i) => (i % 2 ? <em key={i}>{p}</em> : p))}
                </div>
                <CardPictures ids={card.frontImages} cover={card.cover} shown={revealed} />
                {revealed && (
                  <>
                    <hr />
                    {!!s.answer.trim() && (
                      <div className="cs-back" style={{ fontSize: size(s.answer, [21, 32, 26, 21], [160, 400]) }} data-testid="flashcard-back">
                        {s.answer}
                      </div>
                    )}
                    <CardPictures ids={card.backImages} />
                    <CardSounds ids={card.audio} />
                  </>
                )}
              </div>
              {revealed && card.pageId && source !== null && (
                <button
                  type="button"
                  className="cs-source"
                  data-testid="card-source"
                  disabled={!source}
                  onClick={() => {
                    if (!source) return
                    onClose()
                    nav(`/doc/${source.id}?page=${card.pageId}`)
                  }}
                >
                  <BookOpen size={13} /> {source ? `Page ${source.page} · ${source.title}` : 'Its page isn’t in your notebooks any more'}
                </button>
              )}
            </div>
            {revealed ? (
              <div className="cs-grades">
                {(justPractice ? ['Not yet', 'Got it'] : ['Again', 'Hard', 'Good', 'Easy']).map((name, i) => {
                  const g = (justPractice && i === 1 ? 2 : i) as Grade
                  return (
                    <button key={name} type="button" className={`cs-grade cs-g${justPractice && i === 1 ? 2 : i}`} onClick={() => grade(g)} aria-label={justPractice ? name : `${name}, back in ${cardGap(next[i] ?? 1)}`}>
                      <b>{name}</b>
                      {!justPractice && <small>{cardGap(next[i] ?? 1)}</small>}
                    </button>
                  )
                })}
              </div>
            ) : (
              <button type="button" className="cs-show" onClick={() => setRevealed(true)}>
                Show answer
              </button>
            )}
            <div className="cs-quiet">
              <button type="button" onClick={undo} disabled={!history.length} aria-label="Undo the last answer">
                <Undo2 size={15} /> Undo
              </button>
              <button type="button" onClick={skip} disabled={queue.length < 2}>
                <ArrowRightToLine size={15} /> Skip for now
              </button>
            </div>
          </>
        ) : (
          <Finish
            {...{ total, reviewed, forgot, practice, choice }}
            spent={spent.current}
            left={!practice && choice.count > 0 ? ordered(cardPool(cards, decksNow(), key, choice.which, !!more).filter((c) => !answered.includes(c.id)), choice.order, seed) : []}
            fresh={practice || choice.which !== 'due' ? [] : cards.filter((c) => (deck === '*' || c.deck === deck) && neverStudied(c) && c.due <= today && !answered.includes(c.id)).sort((a, b) => a.createdAt.localeCompare(b.createdAt))}
            notDue={cards.some((c) => answered.includes(c.id) && c.due > today)}
            onAgain={again}
            onPractise={() => again(cards.filter((c) => forgot.includes(c.id)), true)}
            onOptions={() => setOptions(true)}
            onClose={onClose}
            undo={history.length ? undo : undefined}
          />
        )}
      </div>
      {options && <OptionsSheet deck={key} choice={choice} onChange={apply} onClose={() => setOptions(false)} />}
    </div>
  )
}

function Finish(p: {
  total: number
  reviewed: number
  forgot: string[]
  practice: boolean
  choice: Choice
  spent: number
  left: Flashcard[]
  fresh: Flashcard[]
  notDue: boolean
  onAgain: (list: Flashcard[], practice: boolean) => void
  onPractise: () => void
  onOptions: () => void
  onClose: () => void
  undo?: () => void
}) {
  const days = useLiveQuery(focusStreak, [], 0)
  const lost = p.forgot.length
  const kept = Math.max(0, p.total - lost)
  const share = Math.round((kept / Math.max(1, p.total)) * 100)
  const small = useMemo(() => {
    if (p.practice) return ['Just practice: when they come back hasn’t changed']
    const out = [p.spent < 60_000 ? 'Under a minute' : `${Math.round(p.spent / 60_000)} min`]
    if (days > 1) out.push(`${days}-day streak`)
    if (p.notDue) out.push('Cards not due were just practice')
    return out
  }, [p.practice, p.spent, days, p.notDue])
  if (!p.total)
    return (
      <div className="cs-done" data-testid="card-done">
        <h3>{p.choice.which === 'hard' ? 'No hard cards yet' : 'No cards to study'}</h3>
        <button type="button" className="cs-show" onClick={p.onOptions}>
          Study options
        </button>
        <button type="button" className="cs-plain" onClick={p.onClose}>
          Done
        </button>
      </div>
    )
  let head = lost ? 'Well done' : 'You remembered every card'
  if (p.practice) head = lost ? 'Good practice' : 'You’ve got them now'
  const next = p.left.slice(0, p.choice.count)
  return (
    <div className="cs-done" data-testid="card-done">
      <div className="cs-ring" style={{ background: `conic-gradient(var(--accent) ${share}%, var(--hover) 0)` }}>
        <span data-testid="card-percent">{share}%</span>
      </div>
      <h3>{head}</h3>
      <div className="cs-tally">{lost ? `${kept} remembered · ${lost} forgotten` : `${kept} remembered`}</div>
      <div className="cs-small">{small.join(' · ')}</div>
      {!!p.left.length && (
        <>
          <b>
            {p.reviewed} done. {p.choice.which === 'due' ? `${p.left.length} more ${p.left.length === 1 ? 'is' : 'are'} due` : `${p.left.length} more to go`}.
          </b>
          <button type="button" className={lost ? 'cs-plain' : 'cs-show'} onClick={() => p.onAgain(next, false)}>
            Another {next.length}
          </button>
        </>
      )}
      {!!lost && (
        <button type="button" className="cs-show" onClick={p.onPractise}>
          {lost === 1 ? 'Practise the one you forgot' : `Practise the ${lost} you forgot`}
        </button>
      )}
      <button type="button" className={!lost && !p.left.length ? 'cs-show' : 'cs-plain'} onClick={p.onClose}>
        Done
      </button>
      {!p.left.length && !!p.fresh.length && (
        <button type="button" className="cs-plain" onClick={() => p.onAgain(p.fresh, false)}>
          {p.fresh.length === 1 ? 'Study 1 more new card' : `Study ${p.fresh.length} more new cards`}
        </button>
      )}
      {p.undo && (
        <button type="button" className="cs-plain cs-undo" onClick={p.undo}>
          <Undo2 size={15} /> Undo
        </button>
      )}
    </div>
  )
}
