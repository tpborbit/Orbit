import { useEffect } from 'react'
import { create } from 'zustand'
import { GlassButton, GlassDialog } from './index'

interface ConfirmReq {
  title: string
  body?: string
  confirmLabel?: string
  danger?: boolean
  resolve: (ok: boolean) => void
}

const useConfirm = create<{ req: ConfirmReq | null; set: (r: ConfirmReq | null) => void }>((set) => ({
  req: null,
  set: (req) => set({ req }),
}))

/** Promise-based confirmation for destructive actions. */
export function confirmDialog(opts: Omit<ConfirmReq, 'resolve'>): Promise<boolean> {
  return new Promise((resolve) => useConfirm.getState().set({ ...opts, resolve }))
}

export function ConfirmHost() {
  const { req, set } = useConfirm()
  const close = (ok: boolean) => {
    req?.resolve(ok)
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
    </GlassDialog>
  )
}
