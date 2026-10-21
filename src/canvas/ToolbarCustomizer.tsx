import { ArrowDown, ArrowUp, RotateCcw } from 'lucide-react'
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
  insert: 'Insert menu (+)',
}

/** Choose which tools appear in the canvas toolbar and in what order. */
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
  return (
    <div className="p-1" data-testid="toolbar-settings">
      <div className="px-2 pt-1 pb-2 text-[12px] text-[var(--text-2)]">Shown in this order. Only the tools section scrolls; colours, sizes, undo and settings stay fixed.</div>
      {items.map((it, i) => (
        <div key={it} className="flex h-11 items-center gap-2 rounded-[12px] px-2 hover:bg-[var(--hover)]">
          <span className="flex-1 text-[15px]">{TOOLBAR_ITEM_LABEL[it]}</span>
          <GlassButton iconOnly size="sm" aria-label={`Move ${TOOLBAR_ITEM_LABEL[it]} up`} icon={<ArrowUp size={15} />} disabled={i === 0} onClick={() => move(i, -1)} />
          <GlassButton iconOnly size="sm" aria-label={`Move ${TOOLBAR_ITEM_LABEL[it]} down`} icon={<ArrowDown size={15} />} disabled={i === items.length - 1} onClick={() => move(i, 1)} />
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
