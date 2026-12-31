import {
  createContext,
  forwardRef,
  useContext,
  useEffect,
  useLayoutEffect,
  useRef,
  useState,
  type ButtonHTMLAttributes,
  type HTMLAttributes,
  type ReactNode,
} from 'react'
import { createPortal } from 'react-dom'
import { X } from 'lucide-react'
import { cx } from '../../lib/util'
import { useBackClose } from '../../app/paper/back'

/* -------------------------------- Panel ------------------------------- */

export function GlassPanel({
  className,
  strong,
  large,
  ...rest
}: HTMLAttributes<HTMLDivElement> & { strong?: boolean; large?: boolean }) {
  return (
    <div
      {...rest}
      className={cx('glass rounded-[var(--radius-lg)]', strong && 'glass-strong', large && 'glass-lg', className)}
    />
  )
}

/* -------------------------------- Button ------------------------------ */

type ButtonVariant = 'plain' | 'primary' | 'danger' | 'glass' | 'ghost'

export interface GlassButtonProps extends ButtonHTMLAttributes<HTMLButtonElement> {
  variant?: ButtonVariant
  size?: 'sm' | 'md' | 'lg'
  icon?: ReactNode
  active?: boolean
  /** square icon-only button; requires aria-label */
  iconOnly?: boolean
}

export const GlassButton = forwardRef<HTMLButtonElement, GlassButtonProps>(function GlassButton(
  { variant = 'plain', size = 'md', icon, active, iconOnly, className, children, type = 'button', ...rest },
  ref,
) {
  const sizes = {
    sm: iconOnly ? 'h-9 w-9' : 'h-9 px-3 text-[13px]',
    md: iconOnly ? 'h-11 w-11' : 'h-11 px-4 text-[15px]',
    lg: iconOnly ? 'h-12 w-12' : 'h-12 px-5 text-[16px]',
  }[size]
  const variants: Record<ButtonVariant, string> = {
    plain: 'glass-control text-[var(--text)]',
    ghost: 'glass-control text-[var(--text-2)]',
    glass: 'glass glass-control text-[var(--text)]',
    primary:
      'glass-btn-primary bg-[var(--accent)] text-[var(--on-accent)] shadow-[0_4px_14px_color-mix(in_srgb,var(--accent)_38%,transparent)] hover:brightness-110 active:scale-[0.97] transition',
    danger: 'bg-[var(--danger)] text-white hover:brightness-110 active:scale-[0.97] transition',
  }
  return (
    <button
      ref={ref}
      type={type}
      aria-pressed={active === undefined ? undefined : active}
      className={cx(
        'glass-btn inline-flex shrink-0 select-none items-center justify-center gap-2 rounded-[12px] font-medium disabled:pointer-events-none disabled:opacity-40',
        sizes,
        variants[variant],
        className,
      )}
      {...rest}
    >
      {icon}
      {!iconOnly && children}
    </button>
  )
})

/* ------------------------------- Toolbar ------------------------------ */

export function GlassToolbar({ className, ...rest }: HTMLAttributes<HTMLDivElement>) {
  return (
    <div
      role="toolbar"
      {...rest}
      className={cx('glass glass-lg flex items-center gap-1 rounded-[20px] p-1.5', className)}
    />
  )
}

/** 'y' inside a vertical toolbar (left/right side): dividers become horizontal lines */
export const ToolbarAxisContext = createContext<'x' | 'y'>('x')

export function ToolbarDivider() {
  const axis = useContext(ToolbarAxisContext)
  return axis === 'y' ? <div className="my-1 h-px w-6 shrink-0 self-center bg-[var(--separator)]" /> : <div className="mx-1 h-6 w-px shrink-0 bg-[var(--separator)]" />
}

/* --------------------------- Floating dock ---------------------------- */

export function GlassFloatingDock({ className, ...rest }: HTMLAttributes<HTMLElement>) {
  return (
    <nav
      {...rest}
      className={cx('glass glass-lg flex items-center justify-around gap-1 rounded-[26px] p-1.5', className)}
    />
  )
}

/* -------------------------- Segmented control ------------------------- */

export function GlassSegmentedControl<T extends string>({
  value,
  onChange,
  options,
  className,
  size = 'md',
  label,
}: {
  value: T
  onChange: (v: T) => void
  options: Array<{ value: T; label: ReactNode; title?: string; disabled?: boolean }>
  className?: string
  size?: 'sm' | 'md'
  label?: string
}) {
  return (
    <div
      role="radiogroup"
      aria-label={label}
      className={cx('glass-seg inline-flex rounded-[12px] bg-[var(--hover)] p-0.5', className)}
    >
      {options.map((o) => {
        const sel = o.value === value
        return (
          <button
            key={o.value}
            type="button"
            role="radio"
            aria-checked={sel}
            title={o.title}
            disabled={o.disabled}
            onClick={() => onChange(o.value)}
            className={cx(
              'glass-seg-item rounded-[10px] font-medium transition-all duration-200 disabled:opacity-40',
              size === 'sm' ? 'h-8 px-2.5 text-[12px]' : 'h-9 px-3.5 text-[13px]',
              sel
                ? 'bg-[var(--glass-fill-strong)] text-[var(--text)] shadow-[0_1px_4px_rgba(0,0,0,0.12)]'
                : 'text-[var(--text-2)] hover:text-[var(--text)]',
            )}
          >
            {o.label}
          </button>
        )
      })}
    </div>
  )
}

/* -------------------------------- Dialog ------------------------------ */

export function GlassDialog({
  open,
  onClose,
  title,
  children,
  footer,
  width = 520,
  dismissible = true,
}: {
  open: boolean
  onClose: () => void
  title: ReactNode
  children: ReactNode
  footer?: ReactNode
  width?: number
  dismissible?: boolean
}) {
  const ref = useRef<HTMLDivElement>(null)
  // Keep the latest onClose without re-running the focus effect: callers pass inline
  // arrows, and re-running it on every keystroke stole focus (iPad keyboard closed).
  const closeRef = useRef(onClose)
  closeRef.current = onClose
  useBackClose(open, () => dismissible && closeRef.current())
  useEffect(() => {
    if (!open) return
    const prev = document.activeElement as HTMLElement | null
    const t = setTimeout(() => {
      // querySelector picks the first match in document order, so ask for the marked field first
      const root = ref.current
      const el = root?.querySelector<HTMLElement>('[data-autofocus]') ?? root?.querySelector<HTMLElement>('input, textarea, select') ?? root?.querySelector<HTMLElement>('button')
      el?.focus()
    }, 30)
    const onKey = (e: KeyboardEvent) => {
      if (e.key === 'Escape' && dismissible) closeRef.current()
    }
    window.addEventListener('keydown', onKey)
    return () => {
      clearTimeout(t)
      window.removeEventListener('keydown', onKey)
      prev?.focus?.()
    }
  }, [open, dismissible])
  if (!open) return null
  return createPortal(
    <div
      className="anim-fade fixed inset-0 z-[100] flex items-end justify-center bg-black/25 p-3 sm:items-center"
      onMouseDown={(e) => {
        if (e.target === e.currentTarget && dismissible) onClose()
      }}
    >
      <div
        ref={ref}
        role="dialog"
        aria-modal="true"
        aria-label={typeof title === 'string' ? title : undefined}
        className="glass glass-strong glass-dialog glass-lg anim-dialog flex max-h-[90dvh] w-full flex-col rounded-[28px]"
        style={{ maxWidth: width }}
      >
        <div className="flex items-center justify-between gap-3 px-5 pt-4 pb-2">
          <h2 className="text-[17px] font-semibold">{title}</h2>
          {dismissible && (
            <GlassButton iconOnly size="sm" aria-label="Close" icon={<X size={18} />} onClick={onClose} />
          )}
        </div>
        <div className="scroll-y min-h-0 flex-1 px-5 pb-4">{children}</div>
        {footer && <div className="flex justify-end gap-2 border-t hairline px-5 py-3">{footer}</div>}
      </div>
    </div>,
    document.body,
  )
}

/* ------------------------------- Popover ------------------------------ */

export function GlassPopover({
  anchor,
  open,
  onClose,
  children,
  placement = 'bottom',
  className,
}: {
  anchor: HTMLElement | null
  open: boolean
  onClose: () => void
  children: ReactNode
  placement?: 'bottom' | 'top' | 'left' | 'right'
  className?: string
}) {
  const ref = useRef<HTMLDivElement>(null)
  const [pos, setPos] = useState<{ left: number; top: number; origin?: string } | null>(null)
  useBackClose(open, onClose)
  useLayoutEffect(() => {
    if (!open || !anchor || !ref.current) return
    const a = anchor.getBoundingClientRect()
    const p = ref.current.getBoundingClientRect()
    const gap = 8
    let left = a.left + a.width / 2 - p.width / 2
    let top = a.bottom + gap
    if (placement === 'top') top = a.top - p.height - gap
    if (placement === 'left') {
      left = a.left - p.width - gap
      top = a.top + a.height / 2 - p.height / 2
    }
    if (placement === 'right') {
      left = a.right + gap
      top = a.top + a.height / 2 - p.height / 2
    }
    if (placement === 'bottom' && top + p.height > window.innerHeight - 8) top = a.top - p.height - gap
    if (placement === 'top' && top < 8) top = a.bottom + gap
    if (placement === 'left' && left < 8) left = a.right + gap
    if (placement === 'right' && left + p.width > window.innerWidth - 8) left = a.left - p.width - gap
    left = Math.max(8, Math.min(left, window.innerWidth - p.width - 8))
    top = Math.max(8, Math.min(top, window.innerHeight - p.height - 8))
    // grow out of the button that opened it
    const ox = Math.max(0, Math.min(p.width, a.left + a.width / 2 - left))
    const oy = Math.max(0, Math.min(p.height, a.top + a.height / 2 - top))
    setPos({ left, top, origin: `${Math.round(ox)}px ${Math.round(oy)}px` })
  }, [open, anchor, placement])
  useEffect(() => {
    if (!open) return
    const onDown = (e: PointerEvent) => {
      if (ref.current?.contains(e.target as Node) || anchor?.contains(e.target as Node)) return
      if (document.body.dataset.confirmOpen) return // a confirmation opened from inside this popover
      onClose()
    }
    const onKey = (e: KeyboardEvent) => e.key === 'Escape' && onClose()
    window.addEventListener('pointerdown', onDown, true)
    window.addEventListener('keydown', onKey)
    return () => {
      window.removeEventListener('pointerdown', onDown, true)
      window.removeEventListener('keydown', onKey)
    }
  }, [open, onClose, anchor])
  if (!open) return null
  return createPortal(
    <div
      ref={ref}
      className={cx('glass glass-strong glass-lg scroll-y fixed z-[90] max-h-[calc(100dvh-16px)] overscroll-contain rounded-[18px] p-2', pos && 'anim-spring', className)}
      style={{ left: pos?.left ?? -9999, top: pos?.top ?? -9999, transformOrigin: pos?.origin }}
    >
      {children}
    </div>,
    document.body,
  )
}

/* ------------------------------ Inspector ----------------------------- */

export function GlassInspector({
  title,
  onClose,
  children,
  className,
}: {
  title: ReactNode
  onClose?: () => void
  children: ReactNode
  className?: string
}) {
  return (
    <aside
      aria-label="Inspector"
      className={cx('glass glass-strong glass-lg anim-pop flex w-[280px] flex-col rounded-[22px]', className)}
    >
      <div className="flex items-center justify-between px-4 pt-3 pb-1">
        <h3 className="text-[13px] font-semibold uppercase tracking-wide text-[var(--text-2)]">{title}</h3>
        {onClose && <GlassButton iconOnly size="sm" aria-label="Close inspector" icon={<X size={16} />} onClick={onClose} />}
      </div>
      <div className="scroll-y max-h-[60dvh] px-4 pb-4">{children}</div>
    </aside>
  )
}

/* ------------------------------- Helpers ------------------------------ */

export function Field({ label, children, hint }: { label: string; children: ReactNode; hint?: ReactNode }) {
  return (
    <label className="flex flex-col gap-1.5">
      <span className="text-[13px] font-medium text-[var(--text-2)]">{label}</span>
      {children}
      {hint && <span className="text-[12px] text-[var(--text-3)]">{hint}</span>}
    </label>
  )
}

export function EmptyState({ icon, title, body, action }: { icon: ReactNode; title: string; body?: ReactNode; action?: ReactNode }) {
  return (
    <div className="flex flex-col items-center justify-center gap-3 px-6 py-14 text-center">
      <div className="flex h-14 w-14 items-center justify-center rounded-2xl bg-[var(--accent-soft)] text-[var(--accent-text)]">
        {icon}
      </div>
      <div className="text-[17px] font-semibold">{title}</div>
      {body && <div className="max-w-sm text-[14px] text-[var(--text-2)]">{body}</div>}
      {action}
    </div>
  )
}

export function ProgressBar({ value, color }: { value: number | null; color?: string }) {
  return (
    <div className="h-1.5 w-full overflow-hidden rounded-full bg-[var(--hover)]">
      <div
        className="h-full rounded-full transition-[width] duration-500"
        style={{ width: `${Math.round((value ?? 0) * 100)}%`, background: color ?? 'var(--accent)' }}
      />
    </div>
  )
}

export function Badge({ children, color }: { children: ReactNode; color?: string }) {
  return (
    <span
      className="inline-flex items-center rounded-full px-2 py-0.5 text-[11px] font-semibold"
      style={{ background: color ? `${color}22` : 'var(--hover)', color: color ?? 'var(--text-2)' }}
    >
      {children}
    </span>
  )
}

export { GlassToastHost, toast } from './toast'
export { ConfirmHost, confirmDialog, passwordDialog, textDialog } from './confirm'
