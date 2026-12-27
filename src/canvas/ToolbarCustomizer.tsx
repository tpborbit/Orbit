import { useRef, useState } from 'react'
import { ArrowDown, ArrowUp, GripVertical, RotateCcw } from 'lucide-react'
import { cx } from '../lib/util'
import type { ToolbarItem } from '../db/types'
import { DEFAULT_SETTINGS, updateSettings } from '../db/repo'
import { GlassButton } from '../components/glass'
import { GlassSwitch as Toggle } from '../components/glass/Switch'

export const TOOLBAR_ITEM_LABEL: Record<ToolbarItem, string> = {
  select: 'Select (box / lasso)',
  hand: 'Pan',
  pen: 'Pen (fountain / ballpoint / brush)',
  pencil: 'Pencil',
  highlighter: 'Highlighter',
  eraser: 'Eraser',
  text: 'Text',
  shape: 'Shapes',
  connector: 'Connector',
  image: 'Image',
  sticker: 'Stickers & GIFs',
  laser: 'Laser pointer',
  record: 'Audio recording',
  underline: 'Underline',
  tape: 'Washi tape',
  ruler: 'Ruler',
  insert: 'Insert menu (+)',
}

const ROW = 44 // px, one row (h-11)

/** Choose which tools appear in the canvas toolbar and in what order (drag the grip, or use the arrows). */
export function ToolbarCustomizer({ items }: { items: ToolbarItem[] }) {
  const all = Object.keys(TOOLBAR_ITEM_LABEL) as ToolbarItem[]
  const hidden = all.filter((i) => !items.includes(i))
  const save = (next: ToolbarItem[]) => void updateSettings({ toolbar: next })
  const move = (i: number, d: -1 | 1) => {
    const j = i + d
    if (j < 0 || j >= items.length) return
    const next = [...items]
    ;[next[i], next[j]] = [next[j], next[i]]
    save(next)
  }
  // drag to reorder: the list follows the finger / Pencil; saved when you let go
  const [dragOrder, setDragOrder] = useState<ToolbarItem[] | null>(null)
  const [dragging, setDragging] = useState<ToolbarItem | null>(null)
  const drag = useRef<{ id: number; startY: number; startIndex: number; item: ToolbarItem } | null>(null)
  const order = dragOrder ?? items
  const onGripDown = (it: ToolbarItem) => (e: React.PointerEvent) => {
    e.preventDefault()
    e.stopPropagation()
    ;(e.currentTarget as Element).setPointerCapture?.(e.pointerId)
    drag.current = { id: e.pointerId, startY: e.clientY, startIndex: items.indexOf(it), item: it }
    setDragOrder(items)
    setDragging(it)
  }
  const onGripMove = (e: React.PointerEvent) => {
    const d = drag.current
    if (!d || d.id !== e.pointerId) return
    const to = Math.max(0, Math.min(items.length - 1, d.startIndex + Math.round((e.clientY - d.startY) / ROW)))
    const next = items.filter((x) => x !== d.item)
    next.splice(to, 0, d.item)
    setDragOrder((cur) => (cur && cur.join() === next.join() ? cur : next))
  }
  const onGripUp = (e: React.PointerEvent) => {
    const d = drag.current
    if (!d || d.id !== e.pointerId) return
    drag.current = null
    if (dragOrder && dragOrder.join() !== items.join()) save(dragOrder)
    setDragOrder(null)
    setDragging(null)
  }
  return (
    <div className="p-1" data-testid="toolbar-settings">
      <div className="px-2 pt-1 pb-2 text-[12px] text-[var(--text-2)]">Drag the handle to change the order. Only the tools section scrolls; colours, sizes, undo and settings stay fixed.</div>
      {order.map((it, i) => (
        <div
          key={it}
          data-testid="toolbar-setting-row"
          className={cx('flex h-11 items-center gap-2 rounded-[12px] px-1 hover:bg-[var(--hover)]', dragging === it && 'bg-[var(--accent-soft)] shadow-[0_6px_18px_rgba(0,0,0,0.12)]')}
        >
          <span
            role="button"
            tabIndex={-1}
            aria-label={`Drag to reorder ${TOOLBAR_ITEM_LABEL[it]}`}
            className="flex h-10 w-8 shrink-0 cursor-grab touch-none items-center justify-center text-[var(--text-3)] active:cursor-grabbing"
            onPointerDown={onGripDown(it)}
            onPointerMove={onGripMove}
            onPointerUp={onGripUp}
            onPointerCancel={onGripUp}
            data-testid="toolbar-setting-grip"
          >
            <GripVertical size={18} />
          </span>
          <span className="flex-1 text-[15px]">{TOOLBAR_ITEM_LABEL[it]}</span>
          <GlassButton iconOnly size="sm" aria-label={`Move ${TOOLBAR_ITEM_LABEL[it]} up`} icon={<ArrowUp size={15} />} disabled={i === 0} onClick={() => move(i, -1)} />
          <GlassButton iconOnly size="sm" aria-label={`Move ${TOOLBAR_ITEM_LABEL[it]} down`} icon={<ArrowDown size={15} />} disabled={i === order.length - 1} onClick={() => move(i, 1)} />
          <Toggle label={`Show ${TOOLBAR_ITEM_LABEL[it]}`} checked onChange={() => items.length > 1 && save(items.filter((x) => x !== it))} />
        </div>
      ))}
      {hidden.map((it) => (
        <div key={it} className="flex h-11 items-center gap-2 rounded-[12px] px-2 opacity-70 hover:bg-[var(--hover)]">
          <span className="flex-1 text-[15px]">{TOOLBAR_ITEM_LABEL[it]}</span>
          <Toggle label={`Show ${TOOLBAR_ITEM_LABEL[it]}`} checked={false} onChange={() => save([...items, it])} />
        </div>
      ))}
      <div className="px-2 pt-2 pb-1">
        <GlassButton size="sm" variant="ghost" icon={<RotateCcw size={14} />} onClick={() => save(DEFAULT_SETTINGS.toolbar)}>
          Reset to default
        </GlassButton>
      </div>
    </div>
  )
}
