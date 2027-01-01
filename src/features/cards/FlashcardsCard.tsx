/* Today's Flashcards as on the iPad (ShellTodayDecks.swift): a "Study now" line, decks as card stacks (hold for
 * Quiz, Edit, Share and more), ＋ New deck, the next 7 days, the daily reminder, and a first-time card that flips. */
import { useEffect, useState } from 'react'
import { useSearchParams } from 'react-router-dom'
import { useLiveQuery } from 'dexie-react-hooks'
import { format, parseISO } from 'date-fns'
import { ArrowLeftRight, Bell, BellOff, BellRing, CircleCheck, FileText, Gauge, Layers, List, ListChecks, Package, Pencil, Play, Plus, RotateCcw, Share2, SlidersHorizontal, Trash2 } from 'lucide-react'
import { db } from '../../db/db'
import type { Flashcard } from '../../db/types'
import { PaperButton, askText, openMenu, useHold, type MenuItem } from '../../app/paper'
import { confirmDialog } from '../../components/glass'
import { toast } from '../../components/glass/toast'
import { useSettings } from '../../stores/settings'
import { isAndroidApp } from '../../native'
import { downloadBlob, toDateKey } from '../../lib/util'
import { useCardsImport } from './CardsImportDialog'
import { deleteDeck, renameDeck, resetDeck, setNewPerDay } from './cards'
import { cardsInfo, type DeckInfo } from './summary'
import { choiceOf, dueNow, moreOf } from './session'
import { StudyDialog } from './Study'
import { OptionsSheet } from './Options'
import { QuizSheet } from './Quiz'
import { AddCardsSheet, DeckCardsSheet } from './DeckSheets'
import { REMINDER_TIMES, reminderText, setReminder, useReminder } from './reminder'
import './cards.css'

export { StudyDialog }

type Open =
  | { kind: 'add'; deck: string }
  | { kind: 'study'; deck: string; all?: boolean; more?: boolean; answerFirst?: boolean }
  | { kind: 'cards' | 'quiz' | 'options'; deck: string }

/** share a file or text with another app (Android: the system share sheet, lib/util downloadBlob) */
async function share(data: { title: string; text?: string; file?: File }) {
  try {
    const file = data.file ?? new File([data.text ?? ''], `${data.title}.txt`, { type: 'text/plain' })
    if (isAndroidApp) return downloadBlob(file, file.name)
    if (data.file) downloadBlob(file, file.name)
    else if (navigator.share) await navigator.share({ title: data.title, text: data.text })
    else {
      await navigator.clipboard.writeText(data.text ?? '')
      toast('Cards copied · paste them into New deck', 'success')
    }
  } catch {
    /* share sheet closed */
  }
}

export function FlashcardsCard() {
  const settings = useSettings()
  const cards = useLiveQuery(() => db.cards.toArray(), [])
  const tasks = useLiveQuery(() => db.tasks.toArray(), [])
  const [open, setOpen] = useState<Open | null>(null)
  // the Flash cards widget's "Study now"
  const [params, setParams] = useSearchParams()
  const study = params.get('study')
  useEffect(() => {
    if (!study) return
    setOpen({ kind: 'study', deck: '*' })
    setParams({}, { replace: true })
  }, [study, setParams])
  if (!cards || !tasks) return null
  const info = cardsInfo(cards, tasks, new Date(), settings.newCardsPerDay)
  const decks = [...info.decks].sort((a, b) => dueNow(b) - dueNow(a) || a.deck.localeCompare(b.deck))
  const due = decks.reduce((n, d) => n + dueNow(d), 0)
  const more = decks.reduce((n, d) => n + moreOf(d), 0)
  const learnt = decks.reduce((n, d) => n + d.learnt, 0)
  const from = decks.filter((d) => dueNow(d) > 0)
  const done = info.doneToday
  const pct = due + done === 0 ? 100 : Math.round((done / (due + done)) * 100)
  const sub = [
    ...(due ? [`About ${Math.max(1, Math.round((due * 12) / 60))} min`, `from ${from.length} deck${from.length === 1 ? '' : 's'}`] : []),
    ...(done ? [`${done} studied today`] : []),
    ...(learnt ? [`${learnt} learnt`] : []),
  ].join(' · ')
  // everything for today: one deck has its own options, several share Today's
  const studyAll = (withMore?: boolean) => {
    const list = decks.filter((d) => dueNow(d) > 0 || (withMore && moreOf(d) > 0))
    if (list.length) setOpen({ kind: 'study', deck: list.length === 1 ? list[0].deck : '*', more: withMore })
  }

  const menu = (d: DeckInfo): MenuItem[] => {
    const name = d.deck
    const nothingDue = dueNow(d) === 0
    const own = d.pace === 'set'
    const auto = d.examTitle ? `Paced to ${d.examTitle}` : 'Samut’s pace'
    return [
      { label: 'Study', icon: <Play size={17} />, disabled: nothingDue && choiceOf(settings.cardStudy?.[name]).which === 'due', onClick: () => setOpen({ kind: 'study', deck: name }) },
      ...(moreOf(d) > 0 ? [{ label: `Study more (${moreOf(d)} new)`, icon: <Plus size={17} />, onClick: () => setOpen({ kind: 'study', deck: name, more: true }) }] : []),
      // (nothing due: every card, the other way round)
      { label: 'Study answer first', icon: <ArrowLeftRight size={17} />, onClick: () => setOpen({ kind: 'study', deck: name, all: nothingDue, answerFirst: true }) },
      { label: 'Study all now', icon: <Layers size={17} />, onClick: () => setOpen({ kind: 'study', deck: name, all: true }) },
      { label: 'Quiz (multiple choice)', icon: <ListChecks size={17} />, disabled: d.total < 4, onClick: () => setOpen({ kind: 'quiz', deck: name }) },
      {
        label: 'New cards a day',
        icon: <Gauge size={17} />,
        items: [
          { label: own ? auto : `${auto} · ${d.perDay}`, checked: !own, onClick: () => void setNewPerDay(name, null) },
          ...[5, 10, 15, 20, 30, 50].map((n) => ({ label: String(n), checked: own && d.perDay === n, onClick: () => void setNewPerDay(name, n) })),
          { label: 'All at once', checked: own && d.perDay > 999, onClick: () => void setNewPerDay(name, 0) },
        ],
      },
      { label: 'Study options…', icon: <SlidersHorizontal size={17} />, onClick: () => setOpen({ kind: 'options', deck: name }) },
      { label: 'Edit cards', icon: <List size={17} />, separator: true, onClick: () => setOpen({ kind: 'cards', deck: name }) },
      { label: 'Add cards…', icon: <Plus size={17} />, onClick: () => setOpen({ kind: 'add', deck: name }) },
      { label: 'Rename…', icon: <Pencil size={17} />, onClick: () => askText({ title: 'Rename deck', value: name, button: 'Rename', done: (to) => void renameDeck(name, to) }) },
      {
        label: 'Share',
        icon: <Share2 size={17} />,
        items: [
          {
            label: 'Export as Anki (.apkg)',
            icon: <Package size={17} />,
            onClick: () =>
              void import('./anki')
                .then((m) => m.exportAnkiDeck(name))
                .then((file) => share({ title: name, file }))
                .catch((e) => toast(`Couldn’t export: ${e instanceof Error ? e.message : String(e)}`, 'error')),
          },
          { label: 'Export as text', icon: <FileText size={17} />, onClick: () => void import('./importFile').then((m) => m.deckAsText(name)).then(async (f) => share({ title: name, text: await f.text() })) },
        ],
      },
      { label: 'Start over', icon: <RotateCcw size={17} />, separator: true, onClick: () => void resetDeck(name) },
      {
        label: 'Delete deck',
        icon: <Trash2 size={17} />,
        danger: true,
        onClick: async () => {
          if (await confirmDialog({ title: `Delete “${name}”?`, body: `Its ${d.total} card${d.total === 1 ? '' : 's'} will be deleted.`, confirmLabel: 'Delete', danger: true })) await deleteDeck(name)
        },
      },
    ]
  }

  return (
    <div data-testid="flashcards-card" className="fc">
      {decks.length ? (
        <>
          <div className="pp-card fc-now" data-testid="cards-study-now">
            <span className="fc-ring" style={{ background: `conic-gradient(var(--accent) ${pct}%, var(--hover) 0)` }}>
              <span>{pct}%</span>
            </span>
            <div className="fc-now-words">
              <b>{due ? `${due} card${due === 1 ? '' : 's'} to study today` : 'All caught up for today'}</b>
              <small>{sub || 'New cards come back when it’s time'}</small>
            </div>
            <PaperButton variant="primary" icon={<Play size={15} />} disabled={!due} onClick={() => studyAll()} data-testid="cards-study-all">
              Study now
            </PaperButton>
            {more > 0 && (
              <div className="fc-more">
                <small>{more === 1 ? '1 new card is waiting for another day' : `${more} new cards are waiting for the next days`}</small>
                <button type="button" className="pp-link" onClick={() => studyAll(true)} data-testid="cards-more">
                  Study more
                </button>
              </div>
            )}
          </div>
          <div className="fc-shelf" data-testid="deck-stacks">
            {decks.map((d) => (
              <DeckStack key={d.deck} d={d} due={dueNow(d)} menu={() => menu(d)} onOpen={() => setOpen(dueNow(d) ? { kind: 'study', deck: d.deck } : { kind: 'cards', deck: d.deck })} />
            ))}
            <button type="button" className="fc-new" onClick={() => setOpen({ kind: 'add', deck: '' })} data-testid="deck-new">
              <Plus size={22} /> New deck
            </button>
          </div>
          <Week days={info.week} />
          <ReminderLine />
        </>
      ) : (
        <FirstDeck onAdd={() => setOpen({ kind: 'add', deck: '' })} />
      )}
      {open?.kind === 'add' && <AddCardsSheet deck={open.deck} onClose={() => setOpen(null)} />}
      {open?.kind === 'study' && <StudyDialog {...open} onClose={() => setOpen(null)} />}
      {open?.kind === 'cards' && <DeckCardsSheet deck={open.deck} cards={cards} onAdd={() => setOpen({ kind: 'add', deck: open.deck })} onOptions={() => setOpen({ kind: 'options', deck: open.deck })} onClose={() => setOpen(null)} />}
      {open?.kind === 'quiz' && <QuizSheet deck={open.deck} cards={cards} each={choiceOf(settings.cardStudy?.[open.deck]).count} onClose={() => setOpen(null)} />}
      {open?.kind === 'options' && <OptionsSheet deck={open.deck} onClose={() => setOpen(null)} />}
    </div>
  )
}

/** a deck drawn as a little stack of cards: name, how much is learnt, cards, and a badge with how many are due */
function DeckStack({ d, due, menu, onOpen }: { d: DeckInfo; due: number; menu: () => MenuItem[]; onOpen: () => void }) {
  const hold = useHold((p) => openMenu(p.el, menu(), d.deck))
  return (
    <button type="button" className="fc-stack" onClick={onOpen} {...hold} data-testid="deck-stack" aria-label={`${d.deck}, ${d.total} cards${due ? `, ${due} to study` : ', nothing due'}. Hold for more`}>
      <i />
      <i />
      <span>
        <b>{d.deck}</b>
        <span className="fc-learnt">
          <span style={{ width: `${Math.round(d.learntFraction * 100)}%` }} />
        </span>
        <small>
          {d.total} card{d.total === 1 ? '' : 's'}
        </small>
        {due ? <em>{due > 999 ? '999+' : due}</em> : <CircleCheck size={17} />}
      </span>
    </button>
  )
}

/** the next 7 days: how many cards each one brings */
function Week({ days }: { days: Array<{ date: string; due: number }> }) {
  if (days.length < 2 || !days.some((d) => d.due > 0)) return null
  const top = Math.max(1, ...days.map((d) => d.due))
  const today = toDateKey()
  const name = (k: string) => (k === today ? 'Today' : format(parseISO(k), 'EEE'))
  return (
    <div data-testid="cards-week">
      <div className="fc-caption">Next 7 days</div>
      <div className="fc-week" role="img" aria-label={`Cards to study in the next 7 days: ${days.map((d) => `${name(d.date)} ${d.due}`).join(', ')}`}>
        {days.map((d) => (
          <span key={d.date}>
            <b>{d.due || ''}</b>
            <i style={{ height: Math.max(2, (44 * d.due) / top) }} />
            <small>{name(d.date)}</small>
          </span>
        ))}
      </div>
    </div>
  )
}

/** "Remind me to study each day" (Android: a notification) */
function ReminderLine() {
  const minute = useReminder((s) => s.minute)
  if (!isAndroidApp) return null
  const pick = async (m: number) => {
    const { OrbitNative } = await import('../../native')
    await OrbitNative.notifyPermission().catch(() => undefined)
    setReminder(m)
    toast(`Each day at ${reminderText(m)}: what’s due to study`, 'success')
  }
  return (
    <button
      type="button"
      className="fc-remind"
      data-on={minute !== null || undefined}
      data-testid="cards-remind"
      onClick={(e) =>
        openMenu(
          e.currentTarget,
          [
            ...REMINDER_TIMES.map((m) => ({ label: reminderText(m), icon: <Bell size={17} />, checked: minute === m, onClick: () => void pick(m) })),
            minute !== null && { label: 'Turn off', icon: <BellOff size={17} />, danger: true, separator: true, onClick: () => setReminder(null) },
          ],
          'A notification with the flashcards and page reviews due that day',
        )
      }
    >
      {minute === null ? <Bell size={14} /> : <BellRing size={14} />}
      {minute === null ? 'Remind me to study each day' : `Daily reminder · ${reminderText(minute)}`}
    </button>
  )
}

/** first time: a sample card that flips, a line to type cards into, Make deck and Import Anki… */
function FirstDeck({ onAdd }: { onAdd: () => void }) {
  const [flipped, setFlipped] = useState(false)
  const [text, setText] = useState('')
  const make = async () => {
    if (!/::| - |–/.test(text)) return onAdd()
    const r = await import('./importFile').then((m) => m.makeDeckFromLines(text))
    if (!r.added) return toast('Write each card as “front :: back”', 'error')
    setText('')
    toast(`Deck “${r.deck}” made. Rename it any time.`, 'success')
  }
  return (
    <div className="fc-first" data-testid="cards-first">
      <button type="button" className="fc-stack" onClick={() => setFlipped((f) => !f)} aria-label="Sample card: Atropine. Tap to flip.">
        <i />
        <i />
        <span>
          <b>{flipped ? 'muscarinic antagonist' : 'Atropine'}</b>
          <small>{flipped ? 'the answer' : 'tap to flip'}</small>
        </span>
      </button>
      <form
        onSubmit={(e) => {
          e.preventDefault()
          void make()
        }}
      >
        <b>Make your first deck</b>
        {/* a textarea: a pasted list keeps its lines, one card each (Enter still makes the deck) */}
        <textarea
          className="pp-field resize-none"
          rows={Math.min(5, Math.max(1, text.split('\n').length))}
          value={text}
          onChange={(e) => setText(e.target.value)}
          onKeyDown={(e) => {
            if (e.key !== 'Enter' || e.shiftKey || text.includes('\n') || e.nativeEvent.isComposing) return
            e.preventDefault()
            void make()
          }}
          placeholder="Atropine :: muscarinic antagonist"
          aria-label="Atropine :: muscarinic antagonist"
          data-testid="cards-first-input"
        />
        <div>
          <PaperButton variant="primary" type="submit" data-testid="cards-first-make">
            Make deck
          </PaperButton>
          <PaperButton onClick={() => useCardsImport.getState().show()}>Import Anki…</PaperButton>
        </div>
      </form>
    </div>
  )
}

/** Focus, on a break: review due flashcards while you rest */
export function BreakCards() {
  const cards = useLiveQuery(() => db.cards.toArray(), []) ?? []
  const [studying, setStudying] = useState(false)
  const due = cards.filter((c: Flashcard) => c.due <= toDateKey()).length
  if (!due && !studying) return null
  return (
    <div className="pp-card fc-now" data-testid="break-cards">
      <div className="fc-now-words">
        <b>Use your break.</b>
        <small>
          {due} flashcard{due === 1 ? '' : 's'} due — a quick review while you rest helps them stick.
        </small>
      </div>
      <PaperButton variant="primary" icon={<Layers size={15} />} onClick={() => setStudying(true)}>
        Review
      </PaperButton>
      {studying && <StudyDialog deck="*" onClose={() => setStudying(false)} />}
    </div>
  )
}
