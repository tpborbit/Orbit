/* The iPad's small questions: one line of text (rename, new …) and a date from a calendar.
 * askText / askDate from anywhere; <AskHost/> is mounted once with the MenuHost. */
import { useEffect, useState } from 'react'
import { create } from 'zustand'
import { PaperButton, PaperField, PaperSheet } from '.'

interface Ask {
  kind: 'text' | 'date'
  title: string
  message?: string
  value?: string
  placeholder?: string
  button: string
  /** a date can be taken away */
  allowNone?: boolean
  allowEmpty?: boolean
  done: (v: string) => void
}
const useAsk = create<{ ask: Ask | null }>(() => ({ ask: null }))

export function askText(o: { allowEmpty?: boolean; title: string; message?: string; value?: string; placeholder?: string; button?: string; done: (v: string) => void }) {
  useAsk.setState({ ask: { kind: 'text', button: 'Save', ...o } })
}
export function askDate(o: { title: string; value?: string; button?: string; allowNone?: boolean; done: (v: string) => void }) {
  useAsk.setState({ ask: { kind: 'date', button: 'Set date', ...o } })
}

export function AskHost() {
  const ask = useAsk((s) => s.ask)
  const [v, setV] = useState('')
  useEffect(() => setV(ask?.value ?? ''), [ask])
  const close = () => useAsk.setState({ ask: null })
  const ok = !!ask?.allowEmpty || !!v.trim()
  const done = () => {
    if (!ok) return
    close()
    ask?.done(v.trim())
  }
  return (
    <PaperSheet open={!!ask} onClose={close} title={ask?.title ?? ''} width={420} confirm={{ label: ask?.button ?? 'Save', onClick: done, disabled: !ok, testid: 'ask-ok' }}>
      {ask?.message && <p className="pp-hint">{ask.message}</p>}
      <form
        onSubmit={(e) => {
          e.preventDefault()
          done()
        }}
      >
        <PaperField
          key={ask?.title}
          type={ask?.kind === 'date' ? 'date' : 'text'}
          value={v}
          onChange={(e) => setV(e.target.value)}
          placeholder={ask?.placeholder}
          aria-label={ask?.placeholder ?? ask?.title}
          data-autofocus
          data-testid="ask-field"
          enterKeyHint="done"
          autoCapitalize="sentences"
        />
      </form>
      {ask?.allowNone && (
        <PaperButton
          onClick={() => {
            close()
            ask.done('')
          }}
        >
          No date
        </PaperButton>
      )}
    </PaperSheet>
  )
}
