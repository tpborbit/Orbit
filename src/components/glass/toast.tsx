import { create } from 'zustand'
import { CircleCheck, CircleAlert, Info, X } from 'lucide-react'
import { newId } from '../../lib/util'
import { OrbitNative, isIosApp } from '../../native'

type Kind = 'info' | 'success' | 'error'
interface Toast {
  id: string
  kind: Kind
  message: string
  action?: { label: string; run: () => void }
}

const useToasts = create<{ items: Toast[]; push: (t: Toast) => void; remove: (id: string) => void }>((set) => ({
  items: [],
  push: (t) => set((s) => ({ items: [...s.items.slice(-3), t] })),
  remove: (id) => set((s) => ({ items: s.items.filter((x) => x.id !== id) })),
}))

const timers = new Map<string, ReturnType<typeof setTimeout>>()

/** `key`: a toast with the same key replaces the one on screen (and restarts its timer) instead of stacking */
/** iPad: toasts are native (the web pages are under the native ones); their buttons run here */
const nativeActions = new Map<string, () => void>()
export function runNativeToastAction(id: string) {
  nativeActions.get(id)?.()
  nativeActions.delete(id)
}

export function toast(message: string, kind: Kind = 'info', opts: { action?: Toast['action']; duration?: number; key?: string } = {}) {
  if (isIosApp) {
    const actionId = opts.action ? newId() : undefined
    if (actionId && opts.action) nativeActions.set(actionId, opts.action.run)
    void OrbitNative.shellReply({ json: JSON.stringify({ kind: 'toast', text: message, error: kind === 'error', action: opts.action?.label, actionId }) }).catch(() => {})
    return
  }
  const id = opts.key ? `key:${opts.key}` : newId()
  const st = useToasts.getState()
  if (opts.key && st.items.some((x) => x.id === id)) useToasts.setState({ items: st.items.map((x) => (x.id === id ? { id, kind, message, action: opts.action } : x)) })
  else st.push({ id, kind, message, action: opts.action })
  clearTimeout(timers.get(id))
  timers.set(
    id,
    setTimeout(() => {
      timers.delete(id)
      useToasts.getState().remove(id)
    }, opts.duration ?? (kind === 'error' ? 7000 : 3500)),
  )
}

export function GlassToastHost() {
  const { items, remove } = useToasts()
  return (
    <div
      aria-live="polite"
      className="pointer-events-none fixed inset-x-0 top-3 z-[200] flex flex-col items-center gap-2 px-3"
    >
      {items.map((t) => (
        <div
          key={t.id}
          role={t.kind === 'error' ? 'alert' : 'status'}
          className="glass glass-strong glass-lg anim-pop pointer-events-auto flex max-w-md items-center gap-3 rounded-[18px] py-2.5 pr-2 pl-4 text-[14px]"
        >
          {t.kind === 'success' ? (
            <CircleCheck size={18} className="shrink-0 text-[var(--success)]" />
          ) : t.kind === 'error' ? (
            <CircleAlert size={18} className="shrink-0 text-[var(--danger)]" />
          ) : (
            <Info size={18} className="shrink-0 text-[var(--accent-text)]" />
          )}
          <span className="min-w-0 flex-1">{t.message}</span>
          {t.action && (
            <button
              className="rounded-lg px-2 py-1 font-semibold text-[var(--accent-text)] hover:bg-[var(--hover)]"
              onClick={() => {
                t.action!.run()
                remove(t.id)
              }}
            >
              {t.action.label}
            </button>
          )}
          <button aria-label="Dismiss" className="rounded-lg p-1 text-[var(--text-3)] hover:bg-[var(--hover)]" onClick={() => remove(t.id)}>
            <X size={16} />
          </button>
        </div>
      ))}
    </div>
  )
}
