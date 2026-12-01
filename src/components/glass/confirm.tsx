import { useEffect, useState } from 'react'
import { create } from 'zustand'
import { GlassButton, GlassDialog } from './index'

interface ConfirmReq {
  title: string
  body?: string
  confirmLabel?: string
  danger?: boolean
  /** a password box (locked PDFs): the typed text comes back through `text` */
  password?: boolean
  /** a plain text box (e.g. a link) with this placeholder */
  textField?: string
  resolve: (ok: boolean, text?: string) => void
}

const useConfirm = create<{ req: ConfirmReq | null; set: (r: ConfirmReq | null) => void }>((set) => ({
  req: null,
  set: (req) => set({ req }),
}))

/** Promise-based confirmation for destructive actions. */
export function confirmDialog(opts: Omit<ConfirmReq, 'resolve'>): Promise<boolean> {
  return new Promise((resolve) => useConfirm.getState().set({ ...opts, resolve }))
}

/** asks for one line of text (e.g. a link); null when cancelled */
export function textDialog(opts: { title: string; body?: string; confirmLabel?: string; placeholder: string }): Promise<string | null> {
  const { placeholder, ...rest } = opts
  return new Promise((resolve) => useConfirm.getState().set({ ...rest, textField: placeholder, resolve: (ok, text) => resolve(ok ? (text ?? '') : null) }))
}

/** asks for a password; null when cancelled */
export function passwordDialog(opts: { title: string; body?: string; confirmLabel?: string }): Promise<string | null> {
  return new Promise((resolve) => useConfirm.getState().set({ ...opts, password: true, resolve: (ok, text) => resolve(ok ? (text ?? '') : null) }))
}

export function ConfirmHost() {
  const { req, set } = useConfirm()
  const [text, setText] = useState('')
  useEffect(() => setText(''), [req])
  const close = (ok: boolean) => {
    req?.resolve(ok, text)
    set(null)
  }
  // lets an open popover (e.g. the colour panel) stay open behind the confirmation
  useEffect(() => {
    if (req) document.body.dataset.confirmOpen = '1'
    else delete document.body.dataset.confirmOpen
  }, [req])
  return (
    <GlassDialog
      open={!!req}
      onClose={() => close(false)}
      title={req?.title ?? ''}
      width={420}
      footer={
        <>
          <GlassButton onClick={() => close(false)}>Cancel</GlassButton>
          <GlassButton data-autofocus variant={req?.danger ? 'danger' : 'primary'} onClick={() => close(true)}>
            {req?.confirmLabel ?? 'Confirm'}
          </GlassButton>
        </>
      }
    >
      {req?.body && <p className="text-[15px] text-[var(--text-2)]">{req.body}</p>}
      {(req?.password || req?.textField) && (
        <input
          type={req.password ? 'password' : 'url'}
          autoFocus
          value={text}
          onChange={(e) => setText(e.target.value)}
          onKeyDown={(e) => e.key === 'Enter' && close(true)}
          placeholder={req.password ? 'Password' : req.textField}
          autoCapitalize="none"
          autoCorrect="off"
          data-testid={req.password ? 'password-field' : 'text-field'}
          className="mt-3 h-11 w-full rounded-xl border border-[var(--border)] bg-[var(--surface-2,transparent)] px-3 text-[15px] outline-none"
        />
      )}
    </GlassDialog>
  )
}
