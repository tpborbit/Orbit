/* Quiz (iPad: ShellCardQuiz): the deck as multiple-choice questions; a card you get wrong comes back today in the
 * deck's normal study (rated Again). */
import { useEffect, useState } from 'react'
import { Check, X } from 'lucide-react'
import type { Flashcard } from '../../db/types'
import { PaperButton, PaperHint, PaperSheet } from '../../app/paper'
import { makeQuiz, rateCard, type QuizQuestion } from './cards'
import { CardPictures } from './pictures'
import './cards.css'

export function QuizSheet({ deck, cards, each, onClose }: { deck: string; cards: Flashcard[]; each: number; onClose: () => void }) {
  const mine = cards.filter((c) => c.deck === deck)
  const [questions, setQuestions] = useState<QuizQuestion[]>(() => makeQuiz(mine, each > 0 ? each : 10))
  const [at, setAt] = useState(0)
  const [picked, setPicked] = useState<number | null>(null)
  const [right, setRight] = useState(0)
  const [missed, setMissed] = useState<Array<QuizQuestion & { lapses: number }>>([])
  const q = questions[at]
  const card = q && mine.find((c) => c.id === q.id)
  const choose = (i: number) => {
    if (!q || picked !== null || i >= q.options.length) return
    setPicked(i)
    if (i === q.answer) return setRight((n) => n + 1)
    setMissed((m) => [...m, { ...q, lapses: card?.lapses ?? 0 }])
    void rateCard(q.id, 0)
  }
  const advance = () => {
    if (picked === null) return
    setPicked(null)
    setAt((n) => n + 1)
  }
  const play = (next: QuizQuestion[]) => {
    if (!next.length) return
    setQuestions(next)
    setAt(0)
    setRight(0)
    setMissed([])
    setPicked(null)
  }
  // only the cards just missed, with new wrong answers from the whole deck
  const practise = () => {
    const backs = [...new Set(mine.map((c) => c.back.trim()).filter(Boolean))]
    play(
      missed.map((m) => {
        const answer = m.options[m.answer]
        const wrong = backs.filter((b) => b.toLowerCase() !== answer.toLowerCase()).sort(() => Math.random() - 0.5).slice(0, 3)
        const options = [answer, ...wrong].sort(() => Math.random() - 0.5)
        return { id: m.id, front: m.front, options, answer: options.indexOf(answer) }
      }),
    )
  }
  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if (['1', '2', '3', '4'].includes(e.key)) choose(Number(e.key) - 1)
      else if (e.key === 'Enter' || e.key === ' ') {
        e.preventDefault()
        advance()
      }
    }
    window.addEventListener('keydown', onKey)
    return () => window.removeEventListener('keydown', onKey)
  })
  const pct = Math.round((right / Math.max(1, questions.length)) * 100)
  // the weakest first: those forgotten most often before, then in the order they were asked
  const weak = [...missed].sort((a, b) => b.lapses - a.lapses)
  return (
    <PaperSheet open onClose={onClose} title={`Quiz · ${deck}`} width={620}>
      {!questions.length ? (
        <PaperHint>A quiz needs at least 4 cards with different answers in “{deck}”.</PaperHint>
      ) : q ? (
        <div className="cq" data-testid="quiz">
          <div className="cs-bar">
            <span style={{ width: `${(at / questions.length) * 100}%` }} />
          </div>
          <PaperHint>
            {at + 1} of {questions.length}
          </PaperHint>
          <div className="cq-front" data-testid="quiz-front">
            {q.front}
            <CardPictures ids={card?.frontImages} cover={card?.cover} shown={picked !== null} />
          </div>
          {q.options.map((o, i) => {
            const state = picked === null ? '' : i === q.answer ? 'cq-right' : i === picked ? 'cq-wrong' : 'cq-dim'
            return (
              <button key={i} type="button" className={`cq-option ${state}`} onClick={() => choose(i)} data-testid={`quiz-option-${i}`}>
                <span>{o}</span>
                {state === 'cq-right' && <Check size={18} />}
                {state === 'cq-wrong' && <X size={18} />}
              </button>
            )
          })}
          {picked !== null && (
            <PaperButton variant="primary" onClick={advance} data-testid="quiz-next">
              {at + 1 < questions.length ? 'Next' : 'See score'}
            </PaperButton>
          )}
        </div>
      ) : (
        <div className="cq" data-testid="quiz-score">
          <h3 className="cq-score">
            {pct >= 80 ? '🎉' : pct >= 50 ? '👍' : '📚'} {right} of {questions.length} right · {pct}%
          </h3>
          {!!weak.length && <PaperHint>{weak.length === 1 ? 'This one comes back in today’s study.' : `These ${weak.length} come back in today’s study.`}</PaperHint>}
          {weak.map((m) => (
            <div key={m.id} className="cq-weak">
              <b>{m.front}</b>
              <span>{m.options[m.answer]}</span>
              {m.lapses > 0 && <small>{m.lapses === 1 ? 'Forgotten once before' : `Forgotten ${m.lapses} times before`}</small>}
            </div>
          ))}
          <div className="cq-buttons">
            <PaperButton onClick={() => play(makeQuiz(mine, questions.length))}>Quiz again</PaperButton>
            <PaperButton variant={weak.length ? 'plain' : 'primary'} onClick={onClose}>
              Done
            </PaperButton>
            {!!weak.length && (
              <PaperButton variant="primary" onClick={practise}>
                {weak.length === 1 ? 'Practise it again' : `Practise these ${weak.length} again`}
              </PaperButton>
            )}
          </div>
        </div>
      )}
    </PaperSheet>
  )
}
