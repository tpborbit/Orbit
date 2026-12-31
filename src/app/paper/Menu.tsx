/* The iPad's pull-down and hold menus: beside what was tapped on a tablet, a sheet from the bottom on a phone.
 * openMenu(anchor, items) from anywhere; <MenuHost/> is mounted once, in the app shell. */
import { useEffect, useLayoutEffect, useRef, useState, type ReactNode } from 'react'
import { createPortal } from 'react-dom'
import { Check, ChevronLeft, ChevronRight } from 'lucide-react'
import { create } from 'zustand'
import { useBackClose } from './back'
import { useMedia } from '../../lib/useMedia'
import './paper.css'

export interface MenuItem {
  label: string
  icon?: ReactNode
  onClick?: () => void
  danger?: boolean
  checked?: boolean
  disabled?: boolean
  /** a line above this item */
  separator?: boolean
  /** items shown in place of the menu */
  items?: MenuItem[]
  testid?: string
}

type Anchor = HTMLElement | { x: number; y: number } | null
const useMenu = create<{ anchor: Anchor; items: MenuItem[] | null; title?: string }>(() => ({ anchor: null, items: null }))

export function openMenu(anchor: Anchor, items: Array<MenuItem | false | null | undefined>, title?: string) {
  useMenu.setState({ anchor, items: items.filter(Boolean) as MenuItem[], title })
}
export const closeMenu = () => useMenu.setState({ items: null, anchor: null })

export function MenuHost() {
  const { items, anchor, title } = useMenu()
  const open = !!items
  const phone = useMedia('(max-width: 767px)')
  const [sub, setSub] = useState<MenuItem | null>(null)
  const ref = useRef<HTMLDivElement>(null)
  const [pos, setPos] = useState<{ left: number; top: number } | null>(null)
  useBackClose(open, () => (sub ? setSub(null) : closeMenu()))
  // (before measuring below: as a plain effect it ran after it and left the menu off the screen)
  useLayoutEffect(() => {
    setSub(null)
    setPos(null)
  }, [items])
  // another page: the menu goes
  useEffect(() => {
    if (!open) return
    const on = () => closeMenu()
    const key = (e: KeyboardEvent) => e.key === 'Escape' && closeMenu()
    window.addEventListener('hashchange', on)
    window.addEventListener('keydown', key)
    return () => {
      window.removeEventListener('hashchange', on)
      window.removeEventListener('keydown', key)
    }
  }, [open])
  useLayoutEffect(() => {
    if (!open || phone || !ref.current) return
    const m = ref.current.getBoundingClientRect()
    const a = anchor instanceof HTMLElement ? anchor.getBoundingClientRect() : { left: anchor?.x ?? 0, right: anchor?.x ?? 0, top: anchor?.y ?? 0, bottom: anchor?.y ?? 0 }
    let left = a.left
    if (left + m.width > innerWidth - 8) left = a.right - m.width
    let top = a.bottom + 6
    if (top + m.height > innerHeight - 8) top = a.top - m.height - 6
    setPos({ left: Math.max(8, Math.min(left, innerWidth - m.width - 8)), top: Math.max(8, Math.min(top, innerHeight - m.height - 8)) })
  }, [open, phone, anchor, items, sub])
  if (!items) return null
  const list = sub?.items ?? items
  return createPortal(
    <div className={phone ? 'pp-scrim pp-scrim-sheet' : 'pp-scrim pp-scrim-clear'} onPointerDown={(e) => e.target === e.currentTarget && closeMenu()}>
      <div ref={ref} role="menu" aria-label={title ?? 'Menu'} className={phone ? 'pp-menu pp-menu-sheet' : 'pp-menu pp-menu-pop'} style={phone ? undefined : { left: pos?.left ?? -9999, top: pos?.top ?? -9999 }}>
        {sub ? (
          <button type="button" className="pp-menu-title pp-menu-back" onClick={() => setSub(null)}>
            <ChevronLeft size={16} /> {sub.label}
          </button>
        ) : (
          title && <div className="pp-menu-title">{title}</div>
        )}
        {list.map((it, i) => (
          <button
            key={`${it.label}-${i}`}
            type="button"
            role="menuitem"
            disabled={it.disabled}
            data-testid={it.testid}
            className={`pp-menu-item${it.danger ? ' pp-danger' : ''}${it.separator ? ' pp-menu-sep' : ''}`}
            onClick={() => {
              if (it.items) return setSub(it)
              closeMenu()
              it.onClick?.()
            }}
          >
            <span className="pp-menu-label">{it.label}</span>
            {it.checked && <Check size={17} />}
            {it.items ? <ChevronRight size={17} /> : it.icon}
          </button>
        ))}
      </div>
    </div>,
    document.body,
  )
}
