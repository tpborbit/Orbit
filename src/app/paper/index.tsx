/* The pieces every page is made of, looking like the iPad's Paper pages (Swift ShellPage): the italic serif title
 * over a ruled line, sections with a small-caps name, buttons, chips, a segmented control, number boxes, the
 * "nothing here" words and sheets. In the other themes the same pieces are cards. All looks are in paper.css. */
import { useEffect, useRef, type ButtonHTMLAttributes, type InputHTMLAttributes, type ReactNode } from 'react'
import { createPortal } from 'react-dom'
import { ChevronLeft, ChevronRight, X, Check } from 'lucide-react'
import { useBackClose } from './back'
import './paper.css'

export { openMenu, closeMenu, MenuHost, type MenuItem } from './Menu'
export { useHold, type HoldPoint } from './useHold'
export { useBackClose, pushBack } from './back'
export { askText, askDate, AskHost } from './ask'

const cls = (...c: Array<string | false | null | undefined>) => c.filter(Boolean).join(' ')

/** a page: scrolls, a column up to 1100 wide with the iPad's margins */
export function PaperPage({ children, className, max = 1100 }: { children: ReactNode; className?: string; max?: number }) {
  return (
    <div className="pp-page">
      <div className={cls('pp-col', className)} style={{ maxWidth: max }}>
        {children}
      </div>
    </div>
  )
}

/** the page's title: a small-caps line, the title, buttons beside it (or under it), and a ruled line */
export function PaperHeader({ title, eyebrow, actions, back }: { title: ReactNode; eyebrow?: ReactNode; actions?: ReactNode; back?: ReactNode }) {
  return (
    <header className="pp-header" data-testid="page-header">
      {back}
      <div className="pp-header-row">
        <div className="pp-header-words">
          {eyebrow !== undefined && <div className="pp-eyebrow">{eyebrow}</div>}
          <h1 className="pp-title page-title">{title}</h1>
        </div>
        {actions && <div className="pp-actions">{actions}</div>}
      </div>
      <div className="pp-rule" />
    </header>
  )
}

/** ‹ above a page's title: up one level */
export function PaperBack({ label, onClick }: { label: string; onClick: () => void }) {
  return (
    <button type="button" className="-ml-2 flex min-h-12 items-center gap-0.5 self-start pr-3 text-[14px] font-medium text-[var(--accent-text)]" onClick={onClick} data-testid="page-back">
      <ChevronLeft size={20} />
      {label}
    </button>
  )
}

/** a planner section: SMALL CAPS NAME (and a link), a ruled line, then what's in it */
export function PaperSection({
  title,
  action,
  children,
  className,
  id,
  testid,
}: {
  title?: ReactNode
  action?: { label: string; onClick: () => void; testid?: string }
  children?: ReactNode
  className?: string
  id?: string
  testid?: string
}) {
  return (
    <section className={cls('pp-section', className)} id={id} data-testid={testid}>
      {(title !== undefined || action) && (
        <div className="pp-section-head">
          <h2 className="pp-caps">{title}</h2>
          {action && (
            <button type="button" className="pp-link" onClick={action.onClick} data-testid={action.testid}>
              {action.label} <span aria-hidden>→</span>
            </button>
          )}
        </div>
      )}
      <div className="pp-section-body">{children}</div>
    </section>
  )
}

/** a plain box (cards in the other themes, and where the iPad draws a box in Paper too) */
export function PaperCard({ children, className, onClick, testid, label }: { children: ReactNode; className?: string; onClick?: () => void; testid?: string; label?: string }) {
  if (onClick)
    return (
      <button type="button" className={cls('pp-card pp-card-tap', className)} onClick={onClick} data-testid={testid} aria-label={label}>
        {children}
      </button>
    )
  return (
    <div className={cls('pp-card', className)} data-testid={testid}>
      {children}
    </div>
  )
}

export interface PaperButtonProps extends ButtonHTMLAttributes<HTMLButtonElement> {
  variant?: 'plain' | 'primary' | 'danger' | 'quiet'
  icon?: ReactNode
  /** only the symbol (give aria-label) */
  square?: boolean
}
export function PaperButton({ variant = 'plain', icon, square, className, children, type = 'button', ...rest }: PaperButtonProps) {
  return (
    <button type={type} className={cls('pp-btn', `pp-btn-${variant}`, square && 'pp-btn-square', className)} {...rest}>
      {icon}
      {children}
    </button>
  )
}

export function PaperChip({ on, children, count, className, ...rest }: ButtonHTMLAttributes<HTMLButtonElement> & { on?: boolean; count?: number }) {
  return (
    <button type="button" aria-pressed={!!on} className={cls('pp-chip', on && 'pp-on', className)} {...rest}>
      {children}
      {count !== undefined && <span className="pp-chip-count">{count}</span>}
    </button>
  )
}
export const PaperChips = ({ children, label, className }: { children: ReactNode; label?: string; className?: string }) => (
  <div className={cls('pp-chips', className)} role="group" aria-label={label}>
    {children}
  </div>
)

export function PaperSegmented<T extends string>({ value, onChange, options, label, className }: { value: T; onChange: (v: T) => void; options: Array<{ value: T; label: ReactNode }>; label?: string; className?: string }) {
  return (
    <div role="radiogroup" aria-label={label} className={cls('pp-seg', className)}>
      {options.map((o) => (
        <button key={o.value} type="button" role="radio" aria-checked={o.value === value} className={cls('pp-seg-item', o.value === value && 'pp-on')} onClick={() => onChange(o.value)}>
          {o.label}
        </button>
      ))}
    </div>
  )
}

/** the number boxes under a page's title: four across, two by two when narrow */
export const PaperStats = ({ children }: { children: ReactNode }) => <div className="pp-stats">{children}</div>
export function PaperStat({ label, value, note, onClick, testid }: { label: string; value: ReactNode; note?: ReactNode; onClick?: () => void; testid?: string }) {
  const Tag = onClick ? 'button' : 'div'
  return (
    <Tag className="pp-stat" onClick={onClick} data-testid={testid} {...(onClick ? { type: 'button' as const } : {})}>
      <span className="pp-stat-label">
        {label}
        {onClick && <ChevronRight size={13} aria-hidden />}
      </span>
      <span className="pp-stat-value">
        {value}
        {note !== undefined && note !== '' && <small>{note}</small>}
      </span>
    </Tag>
  )
}

export function PaperEmpty({ icon, title, body, action }: { icon?: ReactNode; title?: string; body?: ReactNode; action?: ReactNode }) {
  return (
    <div className="pp-empty">
      {icon && <div className="pp-empty-icon">{icon}</div>}
      {title && <div className="pp-empty-title">{title}</div>}
      {body && <p>{body}</p>}
      {action}
    </div>
  )
}

/** a small line of help */
export const PaperHint = ({ children }: { children: ReactNode }) => <p className="pp-hint">{children}</p>

export const PaperField = ({ className, ...rest }: InputHTMLAttributes<HTMLInputElement>) => <input className={cls('pp-field', className)} {...rest} />

/** a text field where Return (or the keyboard's button) adds what was typed */
export function PaperAdd({ placeholder, onAdd, testid, label }: { placeholder: string; onAdd: (text: string) => void; testid?: string; label?: string }) {
  const ref = useRef<HTMLInputElement>(null)
  return (
    <form
      onSubmit={(e) => {
        e.preventDefault()
        const v = ref.current?.value.trim() ?? ''
        if (!v) return
        ref.current!.value = ''
        onAdd(v)
      }}
    >
      <input ref={ref} className="pp-field" placeholder={placeholder} aria-label={label ?? placeholder} enterKeyHint="done" data-testid={testid} />
    </form>
  )
}

/** the round tick of a task or plan line */
export function PaperTick({ done, onClick, label }: { done: boolean; onClick: () => void; label: string }) {
  return (
    <button type="button" role="checkbox" aria-checked={done} aria-label={label} className={cls('pp-tick', done && 'pp-on')} onClick={(e) => (e.stopPropagation(), onClick())}>
      <span>{done && <Check size={14} strokeWidth={3} />}</span>
    </button>
  )
}

/** a sheet over the page, like the iPad's: from the bottom on a phone, in the middle on a tablet.
 *  `confirm` is the button top right; Back, Escape and a tap outside close it. */
export function PaperSheet({
  open,
  onClose,
  title,
  confirm,
  children,
  width = 560,
  testid,
}: {
  open: boolean
  onClose: () => void
  title: string
  confirm?: { label: string; onClick: () => void; disabled?: boolean; testid?: string }
  children: ReactNode
  width?: number
  testid?: string
}) {
  useBackClose(open, onClose)
  const ref = useRef<HTMLDivElement>(null)
  const close = useRef(onClose)
  close.current = onClose
  useEffect(() => {
    if (!open) return
    const prev = document.activeElement as HTMLElement | null
    const t = setTimeout(() => (ref.current?.querySelector<HTMLElement>('[data-autofocus]') ?? ref.current)?.focus(), 30)
    const key = (e: KeyboardEvent) => e.key === 'Escape' && close.current()
    window.addEventListener('keydown', key)
    return () => {
      clearTimeout(t)
      window.removeEventListener('keydown', key)
      prev?.focus?.()
    }
  }, [open])
  if (!open) return null
  return createPortal(
    <div className="pp-scrim" onPointerDown={(e) => e.target === e.currentTarget && onClose()}>
      <div ref={ref} tabIndex={-1} role="dialog" aria-modal="true" aria-label={title} className="pp-sheet" style={{ maxWidth: width }} data-testid={testid}>
        <div className="pp-sheet-head">
          <button type="button" className="pp-sheet-x" aria-label="Close" onClick={onClose}>
            <X size={19} />
          </button>
          <h2>{title}</h2>
          <div className="pp-sheet-confirm">
            {confirm && (
              <PaperButton variant="primary" onClick={confirm.onClick} disabled={confirm.disabled} data-testid={confirm.testid}>
                {confirm.label}
              </PaperButton>
            )}
          </div>
        </div>
        <div className="pp-sheet-body">{children}</div>
      </div>
    </div>,
    document.body,
  )
}

/** a group of rows in a sheet (About, When, Calendar…) */
export function PaperGroup({ title, children, note }: { title?: string; children: ReactNode; note?: ReactNode }) {
  return (
    <div className="pp-group">
      {title && <div className="pp-group-title">{title}</div>}
      <div className="pp-group-box">{children}</div>
      {note && <div className="pp-hint">{note}</div>}
    </div>
  )
}
export function PaperRow({ label, value, onClick, icon, danger, children, testid }: { label: ReactNode; value?: ReactNode; onClick?: (el: HTMLElement) => void; icon?: ReactNode; danger?: boolean; children?: ReactNode; testid?: string }) {
  const body = (
    <>
      {icon && <span className="pp-row-icon">{icon}</span>}
      <span className="pp-row-label">{label}</span>
      {value !== undefined && <span className="pp-row-value">{value}</span>}
      {children}
    </>
  )
  if (onClick)
    return (
      <button type="button" className={cls('pp-row', danger && 'pp-danger')} onClick={(e) => onClick(e.currentTarget)} data-testid={testid}>
        {body}
        {!danger && <ChevronRight size={16} className="pp-row-chev" aria-hidden />}
      </button>
    )
  return (
    <div className="pp-row" data-testid={testid}>
      {body}
    </div>
  )
}

export function PaperToggle({ on, onChange, label }: { on: boolean; onChange: (v: boolean) => void; label: string }) {
  return (
    <button type="button" role="switch" aria-checked={on} aria-label={label} className={cls('pp-switch', on && 'pp-on')} onClick={() => onChange(!on)}>
      <span />
    </button>
  )
}
