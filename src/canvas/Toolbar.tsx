import { useRef, useState, type ReactNode } from 'react'
import { useStore } from 'zustand'
import {
  AlignCenter,
  AlignLeft,
  AlignRight,
  ArrowDownToLine,
  ArrowUpToLine,
  Bold,
  CalendarDays,
  ChevronDown,
  ChevronUp,
  Circle,
  ClipboardPaste,
  Copy,
  Eraser,
  FileText,
  Files,
  FolderKanban,
  Group,
  Hand,
  Heading,
  Highlighter,
  ImagePlus,
  Lasso,
  ListChecks,
  Lock,
  LockOpen,
  Maximize,
  MessageSquareQuote,
  Minus,
  MousePointer2,
  MoveUpRight,
  NotebookText,
  PenLine,
  PenTool,
  Brush,
  Pencil,
  Plus,
  Redo2,
  Repeat,
  RectangleHorizontal,
  Scan,
  Shapes,
  SlidersHorizontal,
  Spline,
  SquareCheckBig,
  StickyNote,
  Target,
  Timer,
  Trash2,
  Type,
  Undo2,
  Ungroup,
  ZoomIn,
  ZoomOut,
  Map as MapIcon,
} from 'lucide-react'
import type { CanvasObject, InputMode, InkTool, ShapeKind, TextVariant, ToolbarItem } from '../db/types'
import { INK_LABEL } from './ink'
import type { EditorStore, Tool } from './store'
import { GlassButton, GlassInspector, GlassPopover, GlassSegmentedControl, GlassToolbar, ToolbarDivider } from '../components/glass'
import { ColorSwatches } from './ColorPicker'
import {
  copySelection,
  deleteSelection,
  duplicateSelection,
  groupSelection,
  hasClipboard,
  reorder,
  toggleLock,
  ungroupSelection,
} from './actions'
import { measureTextHeight } from './text'
import { cx } from '../lib/util'

export type InsertKind =
  | 'text'
  | 'heading'
  | 'sticky'
  | 'callout'
  | 'checklist'
  | 'image'
  | 'task'
  | 'project'
  | 'goal'
  | 'note'
  | 'document'
  | 'pdfPage'
  | 'calendar'
  | 'focus'
  | 'habits'

const TOOL_META: Record<Tool, { label: string; key: string; icon: ReactNode }> = {
  select: { label: 'Select', key: 'V', icon: <MousePointer2 size={20} /> },
  hand: { label: 'Pan', key: 'H', icon: <Hand size={20} /> },
  lasso: { label: 'Lasso', key: 'L', icon: <Lasso size={20} /> },
  fountain: { label: 'Fountain pen', key: 'P', icon: <PenTool size={20} /> },
  pen: { label: 'Pen', key: '', icon: <PenTool size={20} /> },
  ballpoint: { label: 'Ballpoint pen', key: 'N', icon: <PenLine size={20} /> },
  brush: { label: 'Brush pen', key: 'R', icon: <Brush size={20} /> },
  pencil: { label: 'Pencil', key: 'B', icon: <Pencil size={20} /> },
  highlighter: { label: 'Highlighter', key: 'I', icon: <Highlighter size={20} /> },
  eraser: { label: 'Eraser', key: 'E', icon: <Eraser size={20} /> },
  text: { label: 'Text', key: 'T', icon: <Type size={20} /> },
  shape: { label: 'Shapes', key: 'S', icon: <Shapes size={20} /> },
  connector: { label: 'Connector', key: 'C', icon: <Spline size={20} /> },
}

export const TOOLBAR_ITEM_LABEL: Record<ToolbarItem, string> = {
  select: 'Select',
  hand: 'Pan',
  lasso: 'Lasso',
  fountain: 'Fountain pen',
  ballpoint: 'Ballpoint pen',
  brush: 'Brush pen',
  pencil: 'Pencil',
  highlighter: 'Highlighter',
  eraser: 'Eraser',
  text: 'Text',
  shape: 'Shapes',
  connector: 'Connector',
  insert: 'Insert menu (+)',
}

const INK_COLORS = ['#1d1d1f', '#ff3b30', '#0a84ff', '#34c759', '#bf5af2', '#ff9500']
const HL_COLORS = ['#ffcc00', '#34c759', '#5ac8fa', '#ff6482', '#bf5af2', '#ff9500']
const INK_SIZES: Record<InkTool, number[]> = {
  fountain: [2, 3, 5],
  pen: [2, 3, 5],
  ballpoint: [1.5, 2.2, 3.2],
  brush: [4, 7, 12],
  pencil: [1.5, 2.2, 3.5],
  highlighter: [10, 16, 24],
}
const isInk = (t: Tool): t is InkTool => t === 'pen' || t === 'fountain' || t === 'ballpoint' || t === 'brush' || t === 'pencil' || t === 'highlighter'

/**
 * One-row canvas toolbar (Notability-style): the user's tools, then the active
 * tool's colours/sizes inline, then undo/redo. Scrolls sideways when it doesn't fit.
 */
export function MainToolbar({
  store,
  onInsert,
  kind,
  inputMode,
  onInputMode,
  items,
}: {
  store: EditorStore
  onInsert: (k: InsertKind) => void
  kind: 'board' | 'document'
  inputMode: InputMode
  onInputMode: (m: InputMode) => void
  items: ToolbarItem[]
}) {
  const tool = useStore(store, (s) => s.tool)
  const canUndo = useStore(store, (s) => s.undoStack.length > 0)
  const canRedo = useStore(store, (s) => s.redoStack.length > 0)
  const insertRef = useRef<HTMLButtonElement>(null)
  const inputRef = useRef<HTMLButtonElement>(null)
  const [insertOpen, setInsertOpen] = useState(false)
  const [inputOpen, setInputOpen] = useState(false)

  const btn = (t: Tool) => (
    <GlassButton
      key={t}
      iconOnly
      size="md"
      aria-label={`${TOOL_META[t].label}${TOOL_META[t].key ? ` (${TOOL_META[t].key})` : ''}`}
      title={`${TOOL_META[t].label}${TOOL_META[t].key ? ` (${TOOL_META[t].key})` : ''}`}
      icon={TOOL_META[t].icon}
      active={tool === t}
      onClick={() => store.getState().setTool(t)}
    />
  )

  const insertItems: Array<{ k: InsertKind; label: string; icon: ReactNode; group: string }> = [
    { k: 'text', label: 'Text box', icon: <Type size={18} />, group: 'Text' },
    { k: 'heading', label: 'Heading', icon: <Heading size={18} />, group: 'Text' },
    { k: 'sticky', label: 'Sticky note', icon: <StickyNote size={18} />, group: 'Text' },
    { k: 'callout', label: 'Callout', icon: <MessageSquareQuote size={18} />, group: 'Text' },
    { k: 'checklist', label: 'Checklist', icon: <ListChecks size={18} />, group: 'Text' },
    { k: 'image', label: 'Image…', icon: <ImagePlus size={18} />, group: 'Media' },
    { k: 'task', label: 'Task card', icon: <SquareCheckBig size={18} />, group: 'Productivity' },
    { k: 'project', label: 'Project card', icon: <FolderKanban size={18} />, group: 'Productivity' },
    { k: 'goal', label: 'Goal card', icon: <Target size={18} />, group: 'Productivity' },
    { k: 'note', label: 'Note card', icon: <NotebookText size={18} />, group: 'Productivity' },
    { k: 'calendar', label: 'Calendar', icon: <CalendarDays size={18} />, group: 'Widgets' },
    { k: 'focus', label: 'Focus timer', icon: <Timer size={18} />, group: 'Widgets' },
    { k: 'habits', label: 'Habit tracker', icon: <Repeat size={18} />, group: 'Widgets' },
    ...(kind === 'board'
      ? ([
          { k: 'document', label: 'Document link', icon: <FileText size={18} />, group: 'Documents' },
          { k: 'pdfPage', label: 'PDF / notebook page', icon: <Files size={18} />, group: 'Documents' },
        ] as const)
      : []),
  ]
  const groups = [...new Set(insertItems.map((i) => i.group))]

  return (
    <>
      <GlassToolbar className="no-scrollbar max-w-[calc(100vw-24px)] overflow-x-auto" aria-label="Canvas tools" data-testid="main-toolbar">
        {items.map((it) =>
          it === 'insert' ? (
            <GlassButton
              key="insert"
              ref={insertRef}
              iconOnly
              aria-label="Insert"
              title="Insert"
              icon={<Plus size={20} />}
              active={insertOpen}
              onClick={() => setInsertOpen((o) => !o)}
            />
          ) : (
            btn(it)
          ),
        )}
        <ToolOptionsInline store={store} />
        <ToolbarDivider />
        <GlassButton iconOnly aria-label="Undo" title="Undo (⌘Z)" icon={<Undo2 size={20} />} disabled={!canUndo} onClick={() => store.getState().undo()} />
        <GlassButton iconOnly aria-label="Redo" title="Redo (⇧⌘Z)" icon={<Redo2 size={20} />} disabled={!canRedo} onClick={() => store.getState().redo()} />
        <GlassButton
          ref={inputRef}
          iconOnly
          aria-label="Input mode"
          title="Pencil & touch input"
          icon={<SlidersHorizontal size={19} />}
          onClick={() => setInputOpen((o) => !o)}
        />
      </GlassToolbar>
      <GlassPopover anchor={insertRef.current} open={insertOpen} onClose={() => setInsertOpen(false)} className="w-64">
        <div className="scroll-y max-h-[65dvh]">
          {groups.map((g) => (
            <div key={g} className="mb-1">
              <div className="px-3 pt-2 pb-1 text-[11px] font-semibold tracking-wide text-[var(--text-3)] uppercase">{g}</div>
              {insertItems
                .filter((i) => i.group === g)
                .map((i) => (
                  <button
                    key={i.k}
                    className="glass-control flex h-10 w-full items-center gap-3 rounded-[10px] px-3 text-[14px]"
                    onClick={() => {
                      setInsertOpen(false)
                      onInsert(i.k)
                    }}
                  >
                    <span className="text-[var(--text-2)]">{i.icon}</span>
                    {i.label}
                  </button>
                ))}
            </div>
          ))}
        </div>
      </GlassPopover>
      <GlassPopover anchor={inputRef.current} open={inputOpen} onClose={() => setInputOpen(false)} className="w-72 p-3">
        <div className="mb-2 text-[13px] font-semibold">Pencil & touch</div>
        {(
          [
            ['pencil-write-finger-nav', 'Pencil writes, finger scrolls', 'Recommended on iPad'],
            ['pencil-only', 'Pencil only', 'Single fingers are ignored; pinch to zoom'],
            ['finger-draw', 'Finger draws too', 'For iPads without a Pencil'],
          ] as Array<[InputMode, string, string]>
        ).map(([m, label, hint]) => (
          <button
            key={m}
            onClick={() => onInputMode(m)}
            className={cx('glass-control mb-1 flex w-full flex-col items-start rounded-[12px] px-3 py-2 text-left', inputMode === m && 'bg-[var(--accent-soft)]')}
            aria-pressed={inputMode === m}
          >
            <span className="text-[14px] font-medium">{label}</span>
            <span className="text-[12px] text-[var(--text-2)]">{hint}</span>
          </button>
        ))}
        <p className="mt-2 text-[11px] leading-snug text-[var(--text-3)]">
          Customise which tools appear in Settings → Toolbar. Apple Pencil double-tap isn’t available to web apps.
        </p>
      </GlassPopover>
    </>
  )
}

/** Options for the active tool, shown inline in the same toolbar row. */
function ToolOptionsInline({ store }: { store: EditorStore }) {
  const tool = useStore(store, (s) => s.tool)
  const opts = useStore(store, (s) => s.toolOptions)
  const set = store.getState().setToolOptions
  const moreRef = useRef<HTMLButtonElement>(null)
  const [more, setMore] = useState(false)

  if (isInk(tool)) {
    const t = tool
    const o = opts.ink[t] ?? opts.ink.fountain
    const colors = t === 'highlighter' ? HL_COLORS : INK_COLORS
    const sizes = INK_SIZES[t]
    const setInk = (patch: Partial<{ color: string; size: number }>) => set((x) => ({ ...x, ink: { ...x.ink, [t]: { ...(x.ink[t] ?? o), ...patch } } }))
    return (
      <div className="flex shrink-0 items-center" data-testid="tool-options" aria-label={`${t} options`}>
        <ToolbarDivider />
        {colors.map((c) => (
          <button key={c} aria-label={`Colour ${c}`} aria-pressed={o.color === c} onClick={() => setInk({ color: c })} className="flex h-10 w-8 shrink-0 items-center justify-center rounded-full">
            <span
              className={cx('block h-[22px] w-[22px] rounded-full border border-black/10 transition-transform', o.color === c && 'scale-110 ring-2 ring-[var(--accent)] ring-offset-2 ring-offset-[var(--glass-solid)]')}
              style={{ background: c }}
            />
          </button>
        ))}
        <button ref={moreRef} aria-label="More colours and size" onClick={() => setMore((m) => !m)} className="flex h-10 w-8 shrink-0 items-center justify-center rounded-full">
          <span
            className={cx('block h-[22px] w-[22px] rounded-full border border-black/10', !colors.includes(o.color) && 'ring-2 ring-[var(--accent)] ring-offset-2')}
            style={{ background: !colors.includes(o.color) ? o.color : 'conic-gradient(red, yellow, lime, cyan, blue, magenta, red)' }}
          />
        </button>
        <ToolbarDivider />
        {sizes.map((sz) => (
          <button
            key={sz}
            aria-label={`Size ${sz}`}
            aria-pressed={o.size === sz}
            onClick={() => setInk({ size: sz })}
            className="glass-control flex h-10 w-9 shrink-0 items-center justify-center rounded-[12px]"
          >
            <span
              className="block rounded-full"
              style={{
                background: o.color,
                width: Math.min(20, Math.max(4, sz * (t === 'highlighter' ? 0.8 : t === 'brush' ? 1.6 : 2.4))),
                height: Math.min(20, Math.max(4, sz * (t === 'highlighter' ? 0.8 : t === 'brush' ? 1.6 : 2.4))),
                opacity: t === 'highlighter' ? 0.55 : 1,
              }}
            />
          </button>
        ))}
        <GlassPopover anchor={moreRef.current} open={more} onClose={() => setMore(false)} className="w-[270px] p-3">
          <div className="mb-2 text-[12px] font-semibold text-[var(--text-2)]">{INK_LABEL[t]}</div>
          <ColorSwatches value={o.color} onChange={(c) => setInk({ color: c })} />
          <div className="mt-3 mb-1 flex justify-between text-[12px] font-semibold text-[var(--text-2)]">
            <span>Thickness</span>
            <span className="tabular-nums">{o.size.toFixed(1)}</span>
          </div>
          <input
            type="range"
            aria-label="Stroke size"
            min={t === 'highlighter' ? 4 : 0.8}
            max={t === 'highlighter' ? 40 : t === 'brush' ? 24 : 14}
            step={0.2}
            value={o.size}
            onChange={(e) => setInk({ size: Number(e.target.value) })}
            className="w-full accent-[var(--accent)]"
          />
        </GlassPopover>
      </div>
    )
  }
  if (tool === 'eraser') {
    return (
      <div className="flex shrink-0 items-center gap-1" data-testid="tool-options">
        <ToolbarDivider />
        <GlassSegmentedControl
          size="sm"
          label="Eraser mode"
          value={opts.eraser.mode}
          onChange={(mode) => set((x) => ({ ...x, eraser: { ...x.eraser, mode } }))}
          options={[
            { value: 'stroke', label: 'Whole stroke' },
            { value: 'partial', label: 'Partial' },
          ]}
        />
        <input
          type="range"
          aria-label="Eraser size"
          min={6}
          max={60}
          value={opts.eraser.size}
          onChange={(e) => set((x) => ({ ...x, eraser: { ...x.eraser, size: Number(e.target.value) } }))}
          className="mx-1 w-20 accent-[var(--accent)]"
        />
      </div>
    )
  }
  if (tool === 'shape') {
    const kinds: Array<{ k: ShapeKind; icon: ReactNode; label: string }> = [
      { k: 'rect', icon: <RectangleHorizontal size={19} />, label: 'Rectangle' },
      { k: 'ellipse', icon: <Circle size={19} />, label: 'Ellipse' },
      { k: 'line', icon: <Minus size={19} />, label: 'Line' },
      { k: 'arrow', icon: <MoveUpRight size={19} />, label: 'Arrow' },
    ]
    return (
      <div className="flex shrink-0 items-center" data-testid="tool-options">
        <ToolbarDivider />
        {kinds.map((k) => (
          <GlassButton
            key={k.k}
            iconOnly
            size="sm"
            aria-label={k.label}
            title={k.label}
            icon={k.icon}
            active={opts.shape.kind === k.k}
            onClick={() => set((x) => ({ ...x, shape: { ...x.shape, kind: k.k } }))}
          />
        ))}
        <button ref={moreRef} aria-label="Shape colours" onClick={() => setMore((m) => !m)} className="flex h-10 items-center gap-1 rounded-[12px] px-2 hover:bg-[var(--hover)]">
          <span className="block h-[22px] w-[22px] rounded-full border-[3px]" style={{ borderColor: opts.shape.stroke, background: opts.shape.fill || 'transparent' }} />
          <ChevronDown size={14} />
        </button>
        <GlassPopover anchor={moreRef.current} open={more} onClose={() => setMore(false)} className="w-[270px] p-3">
          <div className="mb-1 text-[12px] font-semibold text-[var(--text-2)]">Stroke</div>
          <ColorSwatches value={opts.shape.stroke} onChange={(c) => set((x) => ({ ...x, shape: { ...x.shape, stroke: c } }))} />
          <div className="mt-3 mb-1 text-[12px] font-semibold text-[var(--text-2)]">Fill</div>
          <ColorSwatches allowNone value={opts.shape.fill} onChange={(c) => set((x) => ({ ...x, shape: { ...x.shape, fill: c } }))} />
          <div className="mt-3 mb-1 text-[12px] font-semibold text-[var(--text-2)]">Line width</div>
          <input
            type="range"
            min={1}
            max={12}
            value={opts.shape.strokeWidth}
            onChange={(e) => set((x) => ({ ...x, shape: { ...x.shape, strokeWidth: Number(e.target.value) } }))}
            className="w-full accent-[var(--accent)]"
          />
        </GlassPopover>
      </div>
    )
  }
  if (tool === 'text') {
    const variants: Array<{ value: TextVariant; label: string }> = [
      { value: 'text', label: 'Text' },
      { value: 'heading', label: 'Heading' },
      { value: 'sticky', label: 'Sticky' },
      { value: 'callout', label: 'Callout' },
      { value: 'checklist', label: 'Checklist' },
    ]
    return (
      <div className="flex shrink-0 items-center" data-testid="tool-options">
        <ToolbarDivider />
        <GlassSegmentedControl size="sm" label="Text style" value={opts.text.variant} onChange={(variant) => set((x) => ({ ...x, text: { ...x.text, variant } }))} options={variants} />
      </div>
    )
  }
  if (tool === 'connector') {
    return (
      <div className="flex shrink-0 items-center" data-testid="tool-options">
        <ToolbarDivider />
        <span className="px-2 text-[12px] whitespace-nowrap text-[var(--text-2)]">Tap one object, then another</span>
      </div>
    )
  }
  return null
}

/* --------------------------- Selection bar ---------------------------- */

export function SelectionBar({ store, onInspector, inspectorOpen }: { store: EditorStore; onInspector: () => void; inspectorOpen: boolean }) {
  const selection = useStore(store, (s) => s.selection)
  const objects = useStore(store, (s) => s.objects)
  const tool = useStore(store, (s) => s.tool)
  const editing = useStore(store, (s) => s.editingTextId)
  const sel = selection.map((id) => objects[id]).filter(Boolean) as CanvasObject[]
  if (!sel.length || editing || (tool !== 'select' && tool !== 'lasso')) return null
  const locked = sel.every((o) => o.locked)
  const grouped = sel.some((o) => o.groupId)
  return (
    <GlassToolbar className="anim-pop" aria-label="Selection actions">
      <span className="px-2 text-[13px] font-medium text-[var(--text-2)] tabular-nums">{sel.length} selected</span>
      <ToolbarDivider />
      <GlassButton iconOnly size="sm" aria-label="Duplicate" title="Duplicate (⌘D)" icon={<Copy size={18} />} onClick={() => duplicateSelection(store)} />
      <GlassButton
        iconOnly
        size="sm"
        aria-label="Copy"
        title="Copy (⌘C)"
        icon={<ClipboardPaste size={18} />}
        onClick={() => copySelection(store)}
      />
      <GlassButton iconOnly size="sm" aria-label={locked ? 'Unlock' : 'Lock'} title={locked ? 'Unlock' : 'Lock'} icon={locked ? <LockOpen size={18} /> : <Lock size={18} />} onClick={() => toggleLock(store)} />
      <GlassButton iconOnly size="sm" aria-label="Bring forward" title="Bring forward (⌘])" icon={<ChevronUp size={18} />} onClick={() => reorder(store, 'forward')} />
      <GlassButton iconOnly size="sm" aria-label="Send backward" title="Send backward (⌘[)" icon={<ChevronDown size={18} />} onClick={() => reorder(store, 'backward')} />
      {sel.length > 1 && !grouped && <GlassButton iconOnly size="sm" aria-label="Group" title="Group (⌘G)" icon={<Group size={18} />} onClick={() => groupSelection(store)} />}
      {grouped && <GlassButton iconOnly size="sm" aria-label="Ungroup" title="Ungroup (⇧⌘G)" icon={<Ungroup size={18} />} onClick={() => ungroupSelection(store)} />}
      <GlassButton iconOnly size="sm" aria-label="Delete" title="Delete" icon={<Trash2 size={18} className="text-[var(--danger)]" />} disabled={locked} onClick={() => deleteSelection(store)} />
      <ToolbarDivider />
      <GlassButton iconOnly size="sm" aria-label="Properties" title="Properties" icon={<SlidersHorizontal size={18} />} active={inspectorOpen} onClick={onInspector} />
    </GlassToolbar>
  )
}

/* ------------------------------ Inspector ----------------------------- */

export function CanvasInspector({
  store,
  onClose,
  onOpen,
  onCreateTaskFromText,
}: {
  store: EditorStore
  onClose: () => void
  onOpen: (o: CanvasObject) => void
  onCreateTaskFromText: (o: Extract<CanvasObject, { type: 'text' }>) => void
}) {
  const selection = useStore(store, (s) => s.selection)
  const objects = useStore(store, (s) => s.objects)
  const sel = selection.map((id) => objects[id]).filter(Boolean) as CanvasObject[]
  if (!sel.length) return null
  const commit = (fn: (o: CanvasObject) => CanvasObject | null) => {
    const out = sel.map(fn).filter((o): o is CanvasObject => !!o)
    store.getState().commit(out)
  }
  const types = new Set(sel.map((o) => o.type))
  const only = types.size === 1 ? sel[0].type : null
  const first = sel[0]

  const section = (title: string, children: ReactNode) => (
    <div className="mb-4">
      <div className="mb-2 text-[12px] font-semibold text-[var(--text-2)]">{title}</div>
      {children}
    </div>
  )

  return (
    <GlassInspector title={only ? `${only === 'pdfPage' ? 'Page' : only} properties` : `${sel.length} objects`} onClose={onClose}>
      {only === 'stroke' &&
        first.type === 'stroke' &&
        section(
          'Ink colour',
          <ColorSwatches
            value={first.data.color}
            onChange={(c) => commit((o) => (o.type === 'stroke' ? { ...o, data: { ...o.data, color: c } } : null))}
          />,
        )}
      {only === 'stroke' &&
        first.type === 'stroke' &&
        section(
          'Thickness',
          <input
            type="range"
            min={0.8}
            max={40}
            step={0.2}
            value={first.data.size}
            onChange={(e) => {
              const v = Number(e.target.value)
              commit((o) => (o.type === 'stroke' ? { ...o, data: { ...o.data, size: v } } : null))
            }}
            className="w-full accent-[var(--accent)]"
          />,
        )}
      {only === 'text' && first.type === 'text' && (
        <>
          {section(
            'Style',
            <GlassSegmentedControl
              size="sm"
              value={first.data.variant}
              onChange={(variant) =>
                commit((o) => {
                  if (o.type !== 'text') return null
                  const d = { ...o.data, variant, bold: variant === 'heading' ? true : o.data.bold }
                  if (variant === 'checklist' && !d.items?.length)
                    d.items = d.text
                      .split('\n')
                      .filter((l) => l.trim())
                      .map((text, i) => ({ id: `${o.id}-${i}`, text, done: false }))
                  if (variant !== 'checklist' && o.data.variant === 'checklist') d.text = (o.data.items ?? []).map((i) => i.text).join('\n')
                  if (variant === 'sticky' && !d.fill) d.fill = '#ffe680'
                  if (variant === 'callout' && !d.fill) d.fill = '#e6f0ff'
                  return { ...o, data: d, height: measureTextHeight(d, o.width) }
                })
              }
              options={[
                { value: 'text', label: 'Text' },
                { value: 'heading', label: 'H' },
                { value: 'sticky', label: 'Sticky' },
                { value: 'callout', label: 'Callout' },
                { value: 'checklist', label: '☑︎' },
              ]}
            />,
          )}
          {section(
            'Size',
            <div className="flex items-center gap-2">
              <input
                type="range"
                min={10}
                max={96}
                value={first.data.fontSize}
                onChange={(e) => {
                  const v = Number(e.target.value)
                  commit((o) => (o.type === 'text' ? { ...o, data: { ...o.data, fontSize: v }, height: measureTextHeight({ ...o.data, fontSize: v }, o.width) } : null))
                }}
                className="flex-1 accent-[var(--accent)]"
              />
              <span className="w-8 text-right text-[12px] tabular-nums">{first.data.fontSize}</span>
            </div>,
          )}
          {section(
            'Format',
            <div className="flex gap-1">
              {(['left', 'center', 'right'] as const).map((a) => (
                <GlassButton
                  key={a}
                  iconOnly
                  size="sm"
                  aria-label={`Align ${a}`}
                  active={first.data.align === a}
                  icon={a === 'left' ? <AlignLeft size={16} /> : a === 'center' ? <AlignCenter size={16} /> : <AlignRight size={16} />}
                  onClick={() => commit((o) => (o.type === 'text' ? { ...o, data: { ...o.data, align: a } } : null))}
                />
              ))}
              <GlassButton
                iconOnly
                size="sm"
                aria-label="Bold"
                active={first.data.bold}
                icon={<Bold size={16} />}
                onClick={() => commit((o) => (o.type === 'text' ? { ...o, data: { ...o.data, bold: !o.data.bold }, height: measureTextHeight({ ...o.data, bold: !o.data.bold }, o.width) } : null))}
              />
            </div>,
          )}
          {section('Text colour', <ColorSwatches value={first.data.color} onChange={(c) => commit((o) => (o.type === 'text' ? { ...o, data: { ...o.data, color: c } } : null))} />)}
          {section(
            'Background',
            <ColorSwatches
              allowNone
              colors={['#ffe680', '#ffd1dc', '#c8f7c5', '#cfe8ff', '#e6dcff', '#ffffff', '#1d1d1f']}
              value={first.data.fill}
              onChange={(c) => commit((o) => (o.type === 'text' ? { ...o, data: { ...o.data, fill: c } } : null))}
            />,
          )}
          <GlassButton variant="glass" size="sm" className="w-full" onClick={() => onCreateTaskFromText(first)}>
            Create task from this text
          </GlassButton>
        </>
      )}
      {only === 'shape' && first.type === 'shape' && (
        <>
          {section('Stroke', <ColorSwatches value={first.data.stroke} onChange={(c) => commit((o) => (o.type === 'shape' ? { ...o, data: { ...o.data, stroke: c } } : null))} />)}
          {first.data.kind !== 'line' &&
            first.data.kind !== 'arrow' &&
            section('Fill', <ColorSwatches allowNone value={first.data.fill} onChange={(c) => commit((o) => (o.type === 'shape' ? { ...o, data: { ...o.data, fill: c } } : null))} />)}
          {section(
            'Line width',
            <input
              type="range"
              min={1}
              max={16}
              value={first.data.strokeWidth}
              onChange={(e) => {
                const v = Number(e.target.value)
                commit((o) => (o.type === 'shape' ? { ...o, data: { ...o.data, strokeWidth: v } } : null))
              }}
              className="w-full accent-[var(--accent)]"
            />,
          )}
        </>
      )}
      {only === 'connector' &&
        first.type === 'connector' &&
        section(
          'Connector',
          <div className="flex flex-col gap-3">
            <ColorSwatches value={first.data.color} onChange={(c) => commit((o) => (o.type === 'connector' ? { ...o, data: { ...o.data, color: c } } : null))} />
            <label className="flex items-center gap-2 text-[14px]">
              <input
                type="checkbox"
                checked={first.data.arrow}
                onChange={(e) => commit((o) => (o.type === 'connector' ? { ...o, data: { ...o.data, arrow: e.target.checked } } : null))}
              />
              Arrow head
            </label>
          </div>,
        )}
      {sel.length === 1 && ['task', 'project', 'goal', 'note', 'document', 'pdfPage'].includes(first.type) && (
        <GlassButton variant="primary" size="sm" className="mb-4 w-full" onClick={() => onOpen(first)}>
          Open {first.type === 'pdfPage' ? 'page' : first.type}
        </GlassButton>
      )}
      {section(
        'Arrange',
        <div className="grid grid-cols-4 gap-1">
          <GlassButton iconOnly size="sm" aria-label="Bring to front" title="Bring to front" icon={<ArrowUpToLine size={16} />} onClick={() => reorder(store, 'front')} />
          <GlassButton iconOnly size="sm" aria-label="Bring forward" title="Bring forward" icon={<ChevronUp size={16} />} onClick={() => reorder(store, 'forward')} />
          <GlassButton iconOnly size="sm" aria-label="Send backward" title="Send backward" icon={<ChevronDown size={16} />} onClick={() => reorder(store, 'backward')} />
          <GlassButton iconOnly size="sm" aria-label="Send to back" title="Send to back" icon={<ArrowDownToLine size={16} />} onClick={() => reorder(store, 'back')} />
        </div>,
      )}
      {sel.length === 1 &&
        first.type !== 'connector' &&
        section(
          'Rotation',
          <div className="flex items-center gap-2">
            <input
              type="range"
              min={-180}
              max={180}
              value={Math.round(first.rotation)}
              onChange={(e) => commit((o) => ({ ...o, rotation: Number(e.target.value) }))}
              className="flex-1 accent-[var(--accent)]"
            />
            <span className="w-10 text-right text-[12px] tabular-nums">{Math.round(first.rotation)}°</span>
          </div>,
        )}
      <div className="flex gap-2">
        <GlassButton variant="glass" size="sm" className="flex-1" icon={sel.every((o) => o.locked) ? <LockOpen size={16} /> : <Lock size={16} />} onClick={() => toggleLock(store)}>
          {sel.every((o) => o.locked) ? 'Unlock' : 'Lock'}
        </GlassButton>
        <GlassButton variant="glass" size="sm" className="flex-1 text-[var(--danger)]" icon={<Trash2 size={16} />} onClick={() => deleteSelection(store)}>
          Delete
        </GlassButton>
      </div>
      {hasClipboard() && <p className="mt-3 text-[11px] text-[var(--text-3)]">Clipboard has content — paste with ⌘V.</p>}
    </GlassInspector>
  )
}

/* ---------------------------- Zoom controls --------------------------- */

export function ZoomControls({
  scale,
  onZoomIn,
  onZoomOut,
  onReset,
  onFit,
  onSelection,
  onMinimap,
  minimapOn,
}: {
  scale: number
  onZoomIn: () => void
  onZoomOut: () => void
  onReset: () => void
  onFit: () => void
  onSelection?: () => void
  onMinimap?: () => void
  minimapOn?: boolean
}) {
  return (
    <GlassToolbar aria-label="Zoom" className="gap-0.5 p-1">
      <GlassButton iconOnly size="sm" aria-label="Zoom out" icon={<ZoomOut size={17} />} onClick={onZoomOut} />
      <button onClick={onReset} className="glass-control h-9 min-w-14 rounded-[10px] px-1 text-[12px] font-semibold tabular-nums" title="Reset to 100%">
        {Math.round(scale * 100)}%
      </button>
      <GlassButton iconOnly size="sm" aria-label="Zoom in" icon={<ZoomIn size={17} />} onClick={onZoomIn} />
      <GlassButton iconOnly size="sm" aria-label="Zoom to fit" title="Zoom to fit (⇧1)" icon={<Maximize size={16} />} onClick={onFit} />
      {onSelection && <GlassButton iconOnly size="sm" aria-label="Zoom to selection" title="Zoom to selection (⇧2)" icon={<Scan size={16} />} onClick={onSelection} />}
      {onMinimap && <GlassButton iconOnly size="sm" aria-label="Minimap" title="Minimap" icon={<MapIcon size={16} />} active={minimapOn} onClick={onMinimap} />}
    </GlassToolbar>
  )
}
