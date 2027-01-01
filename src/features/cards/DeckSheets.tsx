/* New deck / add cards, and a deck's list of cards (iPad: ShellCardsAdd, ShellDeckCards) */
import { useState } from 'react'
import { Plus, SlidersHorizontal, Trash2 } from 'lucide-react'
import type { Flashcard } from '../../db/types'
import { PaperButton, PaperEmpty, PaperField, PaperHint, PaperSheet } from '../../app/paper'
import { toast } from '../../components/glass/toast'
import { toDateKey } from '../../lib/util'
import { addCards, deleteCard, parseCards, saveCard } from './cards'
import { neverStudied } from './pace'
import { cardGap } from './session'
import './cards.css'

export function AddCardsSheet({ deck, onClose }: { deck: string; onClose: () => void }) {
  const [name, setName] = useState(deck)
  const [text, setText] = useState('')
  const n = parseCards(text).length
  const add = async () => {
    const list = parseCards(text)
    const added = await addCards(name, list)
    toast(`Added ${added} card${added === 1 ? '' : 's'}${list.length > added ? ` · ${list.length - added} updated` : ''}`, 'success')
    onClose()
  }
  return (
    <PaperSheet open onClose={onClose} title={deck ? 'Add cards' : 'New deck'} width={540} confirm={{ label: n ? `Add ${n}` : 'Add', onClick: () => void add(), disabled: !n || !name.trim(), testid: 'cards-add' }}>
      <PaperField value={name} onChange={(e) => setName(e.target.value)} disabled={!!deck} placeholder="Deck name, like “Pharmacology L14”" aria-label="Deck name" data-testid="cards-deck" data-autofocus={!deck || undefined} />
      <textarea className="pp-field cs-lines" value={text} onChange={(e) => setText(e.target.value)} aria-label="Cards, one per line: question :: answer" data-testid="cards-text" data-autofocus={!!deck || undefined} />
      <PaperHint>
        {n ? `${n} card${n === 1 ? '' : 's'} ready. New cards come back today; each answer then sets when you see the card again.` : 'One card per line: the question, “::” (or a dash or “=”), then the answer.\nAtropine :: muscarinic antagonist\nยาลดไข้ – พาราเซตามอล\nYou can paste a list from your notes.'}
      </PaperHint>
    </PaperSheet>
  )
}

const when = (c: Flashcard, today: string) => {
  if (neverStudied(c)) return 'New'
  if (c.due <= today) return 'Due'
  return `in ${cardGap(Math.round((Date.parse(c.due) - Date.parse(today)) / 864e5))}`
}

export function DeckCardsSheet({ deck, cards, onAdd, onOptions, onClose }: { deck: string; cards: Flashcard[]; onAdd: () => void; onOptions: () => void; onClose: () => void }) {
  const list = cards.filter((c) => c.deck === deck).sort((a, b) => a.front.localeCompare(b.front))
  const [edit, setEdit] = useState<Flashcard | null>(null)
  const [front, setFront] = useState('')
  const [back, setBack] = useState('')
  const today = toDateKey()
  return (
    <>
      <PaperSheet open onClose={onClose} title={deck} width={540} testid="deck-cards">
        <div className="cs-deck-head">
          <PaperButton icon={<SlidersHorizontal size={16} />} onClick={onOptions}>
            Study options
          </PaperButton>
          <PaperButton variant="primary" icon={<Plus size={16} />} onClick={onAdd}>
            Add cards
          </PaperButton>
        </div>
        {list.map((c) => (
          <div key={c.id} className="cs-card-row">
            <button
              type="button"
              onClick={() => {
                setEdit(c)
                setFront(c.front)
                setBack(c.back)
              }}
            >
              <b>{c.front}</b>
              <span>{c.back}</span>
            </button>
            <small data-due={when(c, today) === 'Due' || undefined}>{when(c, today)}</small>
            <button type="button" className="cs-icon" aria-label="Delete card" onClick={() => void deleteCard(c.id)}>
              <Trash2 size={16} />
            </button>
          </div>
        ))}
        {list.length ? <PaperHint>{`${list.length} card${list.length === 1 ? '' : 's'}. Tap one to change it.`}</PaperHint> : <PaperEmpty title="No cards in this deck." />}
      </PaperSheet>
      {edit && (
        <PaperSheet
          open
          onClose={() => setEdit(null)}
          title="Change card"
          width={460}
          confirm={{
            label: 'Save',
            testid: 'card-save',
            disabled: !front.trim() || (!back.trim() && edit.source !== 'picture'),
            onClick: () => {
              void saveCard(edit.id, front, back)
              setEdit(null)
            },
          }}
        >
          <PaperField value={front} onChange={(e) => setFront(e.target.value)} placeholder="Question" aria-label="Question" />
          <PaperField value={back} onChange={(e) => setBack(e.target.value)} placeholder="Answer" aria-label="Answer" />
        </PaperSheet>
      )}
    </>
  )
}
