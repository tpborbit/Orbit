import { isAndroidApp } from '../native'
import { createContext, useContext, useEffect, useRef, useState, type ComponentProps, type ReactNode } from 'react'
import { createPortal } from 'react-dom'
import { nearestSide, SIDE_LABEL, useToolbarSide, type ToolbarSide } from './toolbarPosition'
import { PRESET_COLORS, PalettePanel } from './PalettePanel'
import { CustomIcon } from '../features/icons/customIcons'
import { requestEyedropper } from './Eyedropper'
import { selectAll } from './actions'
import { useCurrentPage } from '../features/share/incoming'
import { useStore } from 'zustand'
import {
  CheckCheck,
  AlignCenter,
  AlignLeft,
  AlignRight,
  ArrowDownToLine,
  ArrowUpToLine,
  Bold,
  Italic,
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
  Sticker,
  RectangleHorizontal,
  Ruler,
  Underline,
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
  SquareDashedMousePointer,
  Brush,
  Pencil,
  Plus,
  Redo2,
  Repeat,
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
  Mic,
  GripHorizontal,
  GripVertical,
  Settings2,
  Camera,
} from 'lucide-react'
import type { CanvasObject, FontKey, InputMode, InkTool, ShapeKind, TextVariant, ToolbarItem } from '../db/types'
import { INK_LABEL } from './ink'
import type { EditorStore, PenType, Tool } from './store'
import { ToolbarCustomizer } from './ToolbarCustomizer'
import { GlassButton, GlassInspector, GlassPopover, GlassSegmentedControl, GlassToolbar, ToolbarAxisContext, ToolbarDivider } from '../components/glass'
import { RecordButton } from '../features/recording/RecordingUI'
import { ColorSwatches } from './ColorPicker'
import { invertColor, useInvert } from './context'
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
import { FONTS, fontStack, measureTextHeight } from './text'
import { cx } from '../lib/util'

export type InsertKind =
  | 'text'
  | 'heading'
  | 'sticky'
  | 'callout'
  | 'checklist'
  | 'image'
  | 'sticker'
  | 'task'
  | 'project'
  | 'goal'
  | 'note'
  | 'document'
  | 'pdfPage'
  | 'calendar'
  | 'focus'
  | 'habits'

/** Laser pointer icon: a pen with a glowing red tip. */
function LaserIcon({ size = 20 }: { size?: number }) {
  return (
    <svg width={size} height={size} viewBox="0 0 24 24" fill="none" aria-hidden>
      <path d="M14 10 L20 4" stroke="currentColor" strokeWidth="2" strokeLinecap="round" />
      <path d="M12.5 11.5 L19 5" stroke="currentColor" strokeWidth="4.5" strokeLinecap="round" opacity="0.25" />
      <circle cx="9" cy="15" r="5" fill="#ff2d55" opacity="0.25" />
      <circle cx="9" cy="15" r="2.6" fill="#ff2d55" />
    </svg>
  )
}

/** a roll of washi with its loose end cut zigzag (the same drawing as the iPad's) */
function TapeRollIcon() {
  return (
    <svg width={20} height={20} viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" aria-hidden>
      <circle cx="10.5" cy="11.5" r="8.5" />
      <circle cx="10.5" cy="11.5" r="3.2" />
      <path d="M10.5 20H22l-2-2.1 2-2.1-2-1.9 2-1.4h-3.06" />
    </svg>
  )
}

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
  laser: { label: 'Laser pointer', key: 'K', icon: <LaserIcon /> },
}

/** default icon of each toolbar item (shown in icon settings) */
export const TOOLBAR_ICON: Record<ToolbarItem, ReactNode> = {
  select: <SquareDashedMousePointer size={20} />,
  hand: TOOL_META.hand.icon,
  pen: TOOL_META.pen.icon,
  pencil: TOOL_META.pencil.icon,
  highlighter: TOOL_META.highlighter.icon,
  eraser: TOOL_META.eraser.icon,
  text: TOOL_META.text.icon,
  shape: TOOL_META.shape.icon,
  connector: TOOL_META.connector.icon,
  image: <ImagePlus size={20} />,
  sticker: <Sticker size={20} />,
  laser: TOOL_META.laser.icon,
  record: <Mic size={20} />,
  ruler: <Ruler size={20} />,
  underline: <Underline size={20} />,
  tape: <TapeRollIcon />,
  insert: <Plus size={20} />,
}

/* popovers open away from the screen edge the toolbar sits on */
const PopSideContext = createContext<'bottom' | 'top' | 'left' | 'right'>('bottom')
const POP_FOR: Record<ToolbarSide, 'bottom' | 'top' | 'left' | 'right'> = { top: 'bottom', bottom: 'top', left: 'right', right: 'left' }
function TbPopover(props: Omit<ComponentProps<typeof GlassPopover>, 'placement'>) {
  return <GlassPopover {...props} placement={useContext(PopSideContext)} />
}

const PEN_TYPES: PenType[] = ['fountain', 'ballpoint', 'brush']
const isPen = (t: Tool): t is PenType => t === 'fountain' || t === 'ballpoint' || t === 'brush'
const isInk = (t: Tool): t is InkTool => t === 'pen' || isPen(t) || t === 'pencil' || t === 'highlighter'

/**
 * Canvas toolbar with three fixed sections so nothing jumps when you switch tools:
 *   [ tools (scrolls if needed) ] [ options for the active tool (fixed width) ] [ undo · redo · settings ]
 */
export function MainToolbar({
  store,
  onInsert,
  kind,
  inputMode,
  onInputMode,
  items,
  recordKey,
  recordTitle,
}: {
  store: EditorStore
  onInsert: (k: InsertKind) => void
  kind: 'board' | 'document'
  inputMode: InputMode
  onInputMode: (m: InputMode) => void
  items: ToolbarItem[]
  /** board/document id for audio recordings */
  recordKey?: string
  recordTitle?: string
}) {
  const tool = useStore(store, (s) => s.tool)
  const penType = useStore(store, (s) => s.toolOptions.penType)
  const canUndo = useStore(store, (s) => s.undoStack.length > 0)
  const canRedo = useStore(store, (s) => s.redoStack.length > 0)
  const insertRef = useRef<HTMLButtonElement>(null)
  const settingsRef = useRef<HTMLButtonElement>(null)
  const penRef = useRef<HTMLButtonElement>(null)
  const [insertOpen, setInsertOpen] = useState(false)
  const [settingsOpen, setSettingsOpen] = useState(false)
  const [settingsTab, setSettingsTab] = useState<'toolbar' | 'input'>('toolbar')
  const [penOpen, setPenOpen] = useState(false)
  const selectRef = useRef<HTMLButtonElement>(null)
  const [selectOpen, setSelectOpen] = useState(false)
  const selectPref = useStore(store, (s) => s.toolOptions.selectMode)
  const inkOpts = useStore(store, (s) => s.toolOptions.ink)
  const inverted = useInvert()
  /** the selected pen / pencil / highlighter is painted in the colour it writes with */
  const tinted = (t: Tool, icon: ReactNode, active: boolean) => {
    if (!isInk(t) || !active) return icon
    const raw = inkOpts[t]?.color
    if (!raw) return icon
    // invert colours: show the colour as it appears on the page (highlighter isn't inverted there)
    const c = inverted && t !== 'highlighter' ? invertColor(raw) : raw
    return (
      <span className="ink-tint flex" style={{ ['--ink' as string]: c }} data-ink-color={c} data-testid={`tool-tint-${t}`}>
        {icon}
      </span>
    )
  }

  const btn = (t: Tool) => (
    <GlassButton
      key={t}
      iconOnly
      size="md"
      aria-label={`${TOOL_META[t].label}${TOOL_META[t].key ? ` (${TOOL_META[t].key})` : ''}`}
      title={`${TOOL_META[t].label}${TOOL_META[t].key ? ` (${TOOL_META[t].key})` : ''}`}
      icon={tinted(t, <CustomIcon k={`tool:${t}`} size={20} fallback={TOOL_META[t].icon} />, tool === t)}
      active={tool === t}
      onClick={() => store.getState().setTool(t)}
    />
  )

  const selectMode: 'box' | 'lasso' = tool === 'lasso' ? 'lasso' : tool === 'select' ? 'box' : selectPref
  const selectBtn = (
    <GlassButton
      key="select"
      ref={selectRef}
      iconOnly
      size="md"
      aria-label={`Select: ${selectMode === 'lasso' ? 'Lasso' : 'Box'} (tap again to switch)`}
      title={`${selectMode === 'lasso' ? 'Lasso (freehand)' : 'Box'} select — tap again to switch, drag inside a selection to move it`}
      icon={<CustomIcon k="tool:select" size={20} fallback={selectMode === 'lasso' ? <Lasso size={20} /> : <SquareDashedMousePointer size={20} />} />}
      active={tool === 'select' || tool === 'lasso'}
      onClick={() => {
        if (tool === 'select' || tool === 'lasso') setSelectOpen((o) => !o)
        else store.getState().setTool(selectPref === 'lasso' ? 'lasso' : 'select')
      }}
      data-testid="select-button"
    />
  )

  const penBtn = (
    <GlassButton
      key="pen"
      ref={penRef}
      iconOnly
      size="md"
      aria-label={`Pen: ${INK_LABEL[penType]} (tap again to change type)`}
      title={`${INK_LABEL[penType]} — tap again to choose pen type`}
      icon={tinted(penType, <CustomIcon k="tool:pen" size={20} fallback={TOOL_META[penType].icon} />, isPen(tool))}
      active={isPen(tool)}
      onClick={() => {
        if (isPen(tool)) setPenOpen((o) => !o)
        else store.getState().setTool(penType)
      }}
      data-testid="pen-button"
    />
  )

  const insertItems: Array<{ k: InsertKind; label: string; icon: ReactNode; group: string }> = [
    { k: 'text', label: 'Text box', icon: <Type size={18} />, group: 'Text' },
    { k: 'heading', label: 'Heading', icon: <Heading size={18} />, group: 'Text' },
    { k: 'sticky', label: 'Sticky note', icon: <StickyNote size={18} />, group: 'Text' },
    { k: 'callout', label: 'Callout', icon: <MessageSquareQuote size={18} />, group: 'Text' },
    { k: 'checklist', label: 'Checklist', icon: <ListChecks size={18} />, group: 'Text' },
    { k: 'image', label: 'Image…', icon: <ImagePlus size={18} />, group: 'Media' },
    { k: 'sticker', label: 'Stickers & GIFs…', icon: <Sticker size={18} />, group: 'Media' },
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

  const side = useToolbarSide((x) => x.side)
  const vertical = side === 'left' || side === 'right'
  const hasPopOptions = tool === 'laser' || tool === 'eraser' || tool === 'shape' || tool === 'text'
  const optionsRef = useRef<HTMLButtonElement>(null)
  const [optionsOpen, setOptionsOpen] = useState(false)
  // vertical bar: is the tools segment scrolled (more tools above / below)? — fades the cut-off edge
  const toolsRef = useRef<HTMLDivElement>(null)
  const [toolsMore, setToolsMore] = useState({ start: false, end: false })
  const checkToolsMore = () => {
    const el = toolsRef.current
    if (!el || !vertical) return setToolsMore((m) => (m.start || m.end ? { start: false, end: false } : m))
    const start = el.scrollTop > 2
    const end = el.scrollTop + el.clientHeight < el.scrollHeight - 2
    setToolsMore((m) => (m.start === start && m.end === end ? m : { start, end }))
  }
  useEffect(() => {
    checkToolsMore()
    const el = toolsRef.current
    if (!el) return
    const ro = new ResizeObserver(() => checkToolsMore())
    ro.observe(el)
    return () => ro.disconnect()
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [vertical, items.length])

  return (
    <ToolbarAxisContext.Provider value={vertical ? 'y' : 'x'}>
    <PopSideContext.Provider value={POP_FOR[side]}>
      {/* Top/bottom: one row (phones < 700 px: two rows — tools, then colours/sizes + undo/redo/settings).
          Left/right: one vertical bar that scrolls if the screen is short. */}
      <GlassToolbar
        className={cx(
          'gap-0',
          vertical
            ? 'no-scrollbar max-h-full flex-col overflow-y-auto overscroll-contain' /* bar scrolls only on very short screens */
            : 'w-fit max-w-[calc(100vw-24px)] overflow-hidden max-[699px]:w-[calc(100vw-24px)] max-[699px]:flex-wrap max-[699px]:gap-y-1',
        )}
        aria-label="Canvas tools"
        aria-orientation={vertical ? 'vertical' : 'horizontal'}
        data-testid="main-toolbar"
        data-side={side}
      >
        <ToolbarGrip vertical={vertical} />
        {/* 1 · tools: the only part that scrolls */}
        <div
          ref={toolsRef}
          className={cx(
            'no-scrollbar flex min-w-0 items-center gap-1',
            // left/right: the tools give up space first and scroll on their own, so colours, sizes and undo stay in view
            vertical ? 'min-h-[100px] shrink-[60] flex-col overflow-y-auto overscroll-contain' : 'flex-initial overflow-x-auto max-[699px]:basis-[calc(100%-28px)]',
            vertical && toolsMore.end && '[mask-image:linear-gradient(to_bottom,black_80%,transparent)]',
            vertical && toolsMore.start && !toolsMore.end && '[mask-image:linear-gradient(to_top,black_80%,transparent)]',
            vertical && toolsMore.start && toolsMore.end && '[mask-image:linear-gradient(to_bottom,transparent,black_20%,black_80%,transparent)]',
          )}
          onScroll={checkToolsMore}
          data-testid="toolbar-tools"
          data-scrollable={vertical && (toolsMore.start || toolsMore.end) ? 'true' : undefined}
        >
          {items.map((it) =>
            it === 'insert' ? (
              <GlassButton key="insert" ref={insertRef} iconOnly aria-label="Insert" title="Insert" icon={<CustomIcon k="tool:insert" size={20} fallback={<Plus size={20} />} />} active={insertOpen} onClick={() => setInsertOpen((o) => !o)} />
            ) : it === 'pen' ? (
              penBtn
            ) : it === 'select' ? (
              selectBtn
            ) : it === 'ruler' || it === 'underline' || it === 'tape' ? (
              null // (these are in the iPad's editor)
            ) : it === 'record' ? (
              recordKey ? <RecordButton key="record" recordKey={recordKey} recordTitle={recordTitle ?? ''} /> : null
            ) : it === 'sticker' ? (
              <GlassButton key="sticker" iconOnly size="md" aria-label="Stickers & GIFs" title="Stickers & GIFs" icon={<CustomIcon k="tool:sticker" size={20} fallback={<Sticker size={20} />} />} onClick={() => onInsert('sticker')} data-testid="sticker-button" />
            ) : it === 'image' ? (
              <GlassButton key="image" iconOnly size="md" aria-label="Add image" title="Add image (photo or file)" icon={<CustomIcon k="tool:image" size={20} fallback={<ImagePlus size={20} />} />} onClick={() => onInsert('image')} data-testid="image-button" />
            ) : (
              btn(it)
            ),
          )}
        </div>
        <div className={cx('contents', !vertical && 'max-[699px]:hidden')}>
          <ToolbarDivider />
        </div>
        {/* 2 · options for the active tool: fixed width so nothing shifts */}
        {vertical ? (
          <div className="flex min-h-0 shrink flex-col items-center" data-testid="tool-options-area">
            {isInk(tool) ? (
              <ToolOptionsInline store={store} />
            ) : hasPopOptions ? (
              <>
                <GlassButton ref={optionsRef} iconOnly aria-label="Tool options" title="Options for this tool" icon={<Settings2 size={19} />} active={optionsOpen} onClick={() => setOptionsOpen((o) => !o)} data-testid="tool-options-button" />
                <TbPopover anchor={optionsRef.current} open={optionsOpen} onClose={() => setOptionsOpen(false)} className="w-[min(380px,calc(100vw-24px))] p-2">
                  <ToolbarAxisContext.Provider value="x">
                    <ToolOptionsInline store={store} />
                  </ToolbarAxisContext.Provider>
                </TbPopover>
              </>
            ) : null}
          </div>
        ) : (
          <div className="flex w-[min(376px,44vw)] shrink-0 items-center overflow-hidden max-[699px]:w-auto max-[699px]:min-w-0 max-[699px]:flex-1 max-[699px]:shrink" data-testid="tool-options-area">
            <ToolOptionsInline store={store} />
          </div>
        )}
        <ToolbarDivider />
        {/* 3 · always reachable */}
        <div className={cx('flex shrink-0 items-center gap-1', vertical && 'flex-col')}>
          <GlassButton iconOnly aria-label="Undo" title="Undo (⌘Z)" icon={<Undo2 size={20} />} disabled={!canUndo} onClick={() => store.getState().undo()} />
          <GlassButton iconOnly aria-label="Redo" title="Redo (⇧⌘Z)" icon={<Redo2 size={20} />} disabled={!canRedo} onClick={() => store.getState().redo()} />
          <GlassButton
            ref={settingsRef}
            iconOnly
            aria-label="Toolbar settings"
            title={isAndroidApp ? 'Customise toolbar & S Pen input' : 'Customise toolbar & Pencil input'}
            icon={<SlidersHorizontal size={19} />}
            active={settingsOpen}
            onClick={() => setSettingsOpen((o) => !o)}
            data-testid="toolbar-settings-button"
          />
        </div>
      </GlassToolbar>

      <TbPopover anchor={selectRef.current} open={selectOpen} onClose={() => setSelectOpen(false)} className="w-64">
        <div className="px-3 pt-1 pb-1 text-[11px] font-semibold tracking-wide text-[var(--text-3)] uppercase">Select by</div>
        {(
          [
            ['select', 'box', 'Box', 'Drag a rectangle', <SquareDashedMousePointer key="b" size={20} />],
            ['lasso', 'lasso', 'Lasso', 'Circle items freehand', <Lasso key="l" size={20} />],
          ] as const
        ).map(([t, mode, label, hint, icon]) => (
          <button
            key={t}
            onClick={() => {
              store.getState().setToolOptions((o) => ({ ...o, selectMode: mode }))
              store.getState().setTool(t)
              setSelectOpen(false)
            }}
            aria-pressed={tool === t}
            className={cx('glass-control flex h-14 w-full items-center gap-3 rounded-[12px] px-3 text-left', tool === t && 'bg-[var(--accent-soft)] text-[var(--accent-text)]')}
          >
            {icon}
            <span className="flex flex-col">
              <span className="text-[14px] font-medium">{label}</span>
              <span className="text-[12px] text-[var(--text-2)]">{hint}</span>
            </span>
          </button>
        ))}
        <div className="mx-2 my-1 h-px bg-[var(--hairline,rgba(127,127,127,0.2))]" />
        {(kind === 'document'
          ? ([
              ['page', 'Select all on this page'],
              ['all', 'Select all in document'],
            ] as const)
          : ([['all', 'Select all']] as const)
        ).map(([scope, label]) => (
          <button
            key={scope}
            onClick={() => {
              const st = store.getState()
              if (st.tool !== 'select' && st.tool !== 'lasso') st.setTool('select')
              const cur = useCurrentPage.getState()
              const owners = scope === 'page' && cur.docId && cur.pageId ? new Set([`${cur.docId}:${cur.pageId}`]) : undefined
              selectAll(store, owners)
              setSelectOpen(false)
            }}
            className="glass-control flex h-11 w-full items-center gap-3 rounded-[12px] px-3 text-left text-[14px] font-medium"
            data-testid={`select-all-${scope}`}
          >
            <CheckCheck size={18} />
            {label}
          </button>
        ))}
        <p className="px-3 pt-1 pb-1 text-[11px] text-[var(--text-3)]">Drag anywhere inside a selection to move it.</p>
      </TbPopover>

      <TbPopover anchor={penRef.current} open={penOpen} onClose={() => setPenOpen(false)} className="w-60">
        <div className="px-3 pt-1 pb-1 text-[11px] font-semibold tracking-wide text-[var(--text-3)] uppercase">Pen type</div>
        {PEN_TYPES.map((p) => (
          <button
            key={p}
            onClick={() => {
              store.getState().setTool(p)
              setPenOpen(false)
            }}
            aria-pressed={tool === p}
            className={cx('glass-control flex h-12 w-full items-center gap-3 rounded-[12px] px-3 text-left text-[14px]', tool === p && 'bg-[var(--accent-soft)] text-[var(--accent-text)]')}
          >
            {TOOL_META[p].icon}
            <span className="flex-1">{INK_LABEL[p]}</span>
            <PenPreview type={p} />
          </button>
        ))}
      </TbPopover>

      <TbPopover anchor={insertRef.current} open={insertOpen} onClose={() => setInsertOpen(false)} className="w-64">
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
      </TbPopover>

      <TbPopover anchor={settingsRef.current} open={settingsOpen} onClose={() => setSettingsOpen(false)} className="w-[340px] p-3">
        <GlassSegmentedControl
          className="mb-3 w-full"
          value={settingsTab}
          onChange={setSettingsTab}
          options={[
            { value: 'toolbar', label: 'Toolbar' },
            { value: 'input', label: isAndroidApp ? 'S Pen & touch' : 'Pencil & touch' },
          ]}
        />
        {settingsTab === 'toolbar' ? (
          <div className="scroll-y max-h-[60dvh]">
            <ToolbarCustomizer items={items} />
          </div>
        ) : (
          <>
            {(
              [
                ['pencil-write-finger-nav', isAndroidApp ? 'Pen writes, finger scrolls' : 'Pencil writes, finger scrolls', isAndroidApp ? 'Recommended with an S Pen' : 'Recommended on iPad'],
                ['pencil-only', isAndroidApp ? 'Pen only' : 'Pencil only', 'Single fingers are ignored; pinch to zoom'],
                ['finger-draw', 'Finger draws too', isAndroidApp ? 'For tablets without a pen' : 'For iPads without a Pencil'],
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
            {!isAndroidApp && <p className="mt-2 text-[11px] leading-snug text-[var(--text-3)]">Apple Pencil double‑tap isn’t available to web apps.</p>}
          </>
        )}
      </TbPopover>
    </PopSideContext.Provider>
    </ToolbarAxisContext.Provider>
  )
}

/** Grip at the start of the toolbar: drag it to any side of the screen (snaps to the nearest side),
 *  or tap it to pick a side. The choice is remembered on this device. */
function ToolbarGrip({ vertical }: { vertical: boolean }) {
  const { side, setSide } = useToolbarSide()
  const ref = useRef<HTMLButtonElement>(null)
  const [menu, setMenu] = useState(false)
  const [drag, setDrag] = useState<null | { target: ToolbarSide; box: DOMRect }>(null)
  const onPointerDown = (e: React.PointerEvent<HTMLButtonElement>) => {
    if (e.button !== 0) return
    const el = e.currentTarget
    const bar = el.closest<HTMLElement>('[data-testid=main-toolbar]')
    const area = el.closest<HTMLElement>('[data-testid=editor]') ?? document.body
    const id = e.pointerId
    const x0 = e.clientX
    const y0 = e.clientY
    let dragging = false
    try {
      el.setPointerCapture(id)
    } catch {
      /* ignore */
    }
    // the toolbar may be zoomed (phone toolbar size): convert screen px to its own px
    const scale = bar ? bar.getBoundingClientRect().width / (bar.offsetWidth || 1) || 1 : 1
    const move = (ev: PointerEvent) => {
      if (ev.pointerId !== id) return
      const dx = ev.clientX - x0
      const dy = ev.clientY - y0
      if (!dragging && Math.hypot(dx, dy) < 6) return
      dragging = true
      const box = area.getBoundingClientRect()
      if (bar) {
        bar.style.transform = `translate(${dx / scale}px, ${dy / scale}px)`
        bar.style.opacity = '0.85'
        bar.style.transition = 'none'
      }
      setDrag({ target: nearestSide(ev.clientX, ev.clientY, box), box })
    }
    const up = (ev: PointerEvent) => {
      if (ev.pointerId !== id) return
      window.removeEventListener('pointermove', move)
      window.removeEventListener('pointerup', up)
      window.removeEventListener('pointercancel', up)
      if (bar) {
        bar.style.transform = ''
        bar.style.opacity = ''
        bar.style.transition = ''
      }
      setDrag(null)
      if (dragging) {
        if (ev.type === 'pointerup') setSide(nearestSide(ev.clientX, ev.clientY, area.getBoundingClientRect()))
      } else setMenu((m) => !m)
    }
    window.addEventListener('pointermove', move)
    window.addEventListener('pointerup', up)
    window.addEventListener('pointercancel', up)
  }
  return (
    <>
      <button
        ref={ref}
        type="button"
        aria-label={`Move toolbar (now: ${SIDE_LABEL[side]})`}
        title="Drag to move the toolbar to any side · tap to choose"
        onPointerDown={onPointerDown}
        onKeyDown={(e) => (e.key === 'Enter' || e.key === ' ') && (e.preventDefault(), setMenu((m) => !m))}
        className={cx(
          'flex shrink-0 cursor-grab touch-none items-center justify-center rounded-[10px] text-[var(--text-3)] select-none hover:bg-[var(--hover)] active:cursor-grabbing',
          vertical ? 'h-6 w-10' : 'h-10 w-6',
        )}
        data-testid="toolbar-grip"
      >
        {vertical ? <GripHorizontal size={16} /> : <GripVertical size={16} />}
      </button>
      <TbPopover anchor={ref.current} open={menu} onClose={() => setMenu(false)} className="w-56">
        <div className="px-3 pt-1 pb-1 text-[11px] font-semibold tracking-wide text-[var(--text-3)] uppercase">Toolbar position</div>
        {(['top', 'bottom', 'left', 'right'] as const).map((s) => (
          <button
            key={s}
            role="menuitemradio"
            aria-checked={side === s}
            onClick={() => {
              setSide(s)
              setMenu(false)
            }}
            className={cx('flex min-h-11 w-full items-center gap-3 rounded-[12px] px-3 text-left text-[14px] hover:bg-[var(--hover)]', side === s && 'bg-[var(--accent-soft)] font-medium')}
          >
            <SideIcon side={s} />
            {SIDE_LABEL[s]}
          </button>
        ))}
        <p className="px-3 pt-1 pb-1 text-[11px] leading-snug text-[var(--text-3)]">Tip: drag the grip to any side. Remembered on this device.</p>
      </TbPopover>
      {drag &&
        createPortal(
          <div className="pointer-events-none fixed z-[95]" style={{ left: drag.box.left, top: drag.box.top, width: drag.box.width, height: drag.box.height }} data-testid="toolbar-drop-zones">
            {(['top', 'bottom', 'left', 'right'] as const).map((s) => (
              <div
                key={s}
                className={cx(
                  'absolute rounded-full transition-all',
                  s === 'top' && 'inset-x-[15%] top-2 h-2',
                  s === 'bottom' && 'inset-x-[15%] bottom-2 h-2',
                  s === 'left' && 'inset-y-[15%] left-2 w-2',
                  s === 'right' && 'inset-y-[15%] right-2 w-2',
                  drag.target === s ? 'bg-[var(--accent)] shadow-[0_0_16px_var(--accent)]' : 'bg-[var(--accent)]/25',
                )}
                data-active={drag.target === s || undefined}
                data-zone={s}
              />
            ))}
          </div>,
          document.body,
        )}
    </>
  )
}

function SideIcon({ side }: { side: ToolbarSide }) {
  const bar = { top: 'left-1 right-1 top-1 h-1', bottom: 'left-1 right-1 bottom-1 h-1', left: 'top-1 bottom-1 left-1 w-1', right: 'top-1 bottom-1 right-1 w-1' }[side]
  return (
    <span className="relative block h-5 w-6 shrink-0 rounded-[5px] border-[1.5px] border-current opacity-80">
      <span className={cx('absolute rounded-full bg-current', bar)} />
    </span>
  )
}

/** a highlighter stroke that is a straight line */
function StraightIcon() {
  return (
    <svg width={20} height={20} viewBox="0 0 20 20" fill="none" aria-hidden>
      <path d="M3 13 Q6 9 9 12 T15 10" stroke="currentColor" strokeOpacity={0.35} strokeWidth={2} strokeLinecap="round" />
      <path d="M3 15.5 H17" stroke="currentColor" strokeWidth={3.2} strokeLinecap="round" />
    </svg>
  )
}

/** Tiny stroke sample so pen types are recognisable in the picker. */
function PenPreview({ type }: { type: PenType }) {
  const d =
    type === 'brush'
      ? 'M2 14 C 10 2, 18 2, 26 10 S 40 16, 46 6 L 46 8 C 40 18, 30 14, 26 12 S 12 6, 2 14 Z'
      : type === 'fountain'
        ? 'M2 12 C 10 4, 18 4, 26 10 S 40 15, 46 7 L 46 8.2 C 40 16.5, 30 13, 26 11.4 S 12 6, 2 12.8 Z'
        : 'M2 11.4 C 10 4, 18 4, 26 10 S 40 15, 46 7 L 46 8.6 C 40 16.6, 30 12, 26 11.6 S 10 5.6, 2 12.6 Z'
  return (
    <svg width="48" height="18" viewBox="0 0 48 18" aria-hidden>
      <path d={d} fill="currentColor" />
    </svg>
  )
}

const SLOT_SCALE = (t: InkTool) => (t === 'highlighter' ? 0.75 : t === 'brush' ? 1.4 : 2.2)

/** Options for the active tool, shown in the fixed-width middle section. */
function ToolOptionsInline({ store }: { store: EditorStore }) {
  const tool = useStore(store, (s) => s.tool)
  const inverted = useInvert()
  const opts = useStore(store, (s) => s.toolOptions)
  const set = store.getState().setToolOptions
  const anchorEls = useRef<Record<string, HTMLButtonElement | null>>({})
  const v = useContext(ToolbarAxisContext) === 'y' // vertical toolbar (left/right side)
  const [edit, setEdit] = useState<null | { kind: 'size'; slot: number } | { kind: 'color'; index: number } | { kind: 'add' }>(null)

  /* ---- hold a palette colour, then drag to move it ---- */
  const paletteRef = useRef<HTMLDivElement>(null)
  const [drag, setDrag] = useState<null | { from: number; over: number }>(null)
  const dragRef = useRef<null | { from: number; over: number }>(null)
  const suppressClick = useRef(false)
  const commitOrder = useRef<(from: number, to: number) => void>(() => {})
  const holdStart = (e: React.PointerEvent<HTMLButtonElement>, index: number) => {
    if (e.button !== 0) return
    const el = e.currentTarget
    const id = e.pointerId
    const x0 = e.clientX
    const y0 = e.clientY
    let started = false
    const slotAt = (clientX: number, clientY: number) => {
      const box = paletteRef.current
      if (!box) return index
      const kids = box.querySelectorAll<HTMLElement>('[data-testid=palette-colour]')
      let best = index
      let bestD = Infinity
      kids.forEach((k, i) => {
        const r = k.getBoundingClientRect()
        const d = v ? Math.abs(clientY - (r.top + r.height / 2)) : Math.abs(clientX - (r.left + r.width / 2))
        if (d < bestD) {
          bestD = d
          best = i
        }
      })
      return best
    }
    // keep the palette row, the toolbar and the page perfectly still while a colour is dragged
    let unlock = () => {}
    const lockScroll = () => {
      const els: HTMLElement[] = []
      for (let n: HTMLElement | null = paletteRef.current; n; n = n.parentElement) els.push(n)
      // plus every scrolling row inside the toolbar (tool row, options row…)
      let root: HTMLElement | null = paletteRef.current
      while (root && !root.querySelector('[data-testid=toolbar-tools]')) root = root.parentElement
      root?.querySelectorAll<HTMLElement>('*').forEach((n) => {
        const cs = getComputedStyle(n)
        const scrolls = (o: string) => o === 'auto' || o === 'scroll'
        if ((scrolls(cs.overflowX) || scrolls(cs.overflowY)) && !els.includes(n)) els.push(n)
      })
      if (document.scrollingElement) els.push(document.scrollingElement as HTMLElement)
      const saved = els.map((n) => ({ n, left: n.scrollLeft, top: n.scrollTop, overflow: n.style.overflow, touch: n.style.touchAction }))
      for (const v of saved) {
        v.n.style.overflow = 'hidden'
        v.n.style.touchAction = 'none'
      }
      const hold = () => {
        for (const v of saved) {
          if (v.n.scrollLeft !== v.left) v.n.scrollLeft = v.left
          if (v.n.scrollTop !== v.top) v.n.scrollTop = v.top
        }
      }
      window.addEventListener('scroll', hold, true)
      unlock = () => {
        window.removeEventListener('scroll', hold, true)
        for (const v of saved) {
          v.n.style.overflow = v.overflow
          v.n.style.touchAction = v.touch
        }
        unlock = () => {}
      }
    }
    const timer = window.setTimeout(() => {
      started = true
      lockScroll()
      dragRef.current = { from: index, over: index }
      setDrag(dragRef.current)
      suppressClick.current = true
      try {
        el.setPointerCapture(id)
      } catch {
        /* ignore */
      }
      navigator.vibrate?.(10)
    }, 380)
    const move = (ev: PointerEvent) => {
      if (ev.pointerId !== id) return
      if (!started) {
        if (Math.hypot(ev.clientX - x0, ev.clientY - y0) > 8) end()
        return
      }
      const over = slotAt(ev.clientX, ev.clientY)
      if (dragRef.current && over !== dragRef.current.over) {
        dragRef.current = { ...dragRef.current, over }
        setDrag(dragRef.current)
      }
    }
    const up = (ev: PointerEvent) => {
      if (ev.pointerId !== id) return
      if (started && dragRef.current) {
        const { from, over } = dragRef.current
        if (from !== over) commitOrder.current(from, over)
      }
      end()
    }
    // while dragging, stop the palette row from scrolling instead (iOS)
    const noScroll = (ev: TouchEvent) => {
      if (started) ev.preventDefault()
    }
    const end = () => {
      clearTimeout(timer)
      window.removeEventListener('pointermove', move)
      window.removeEventListener('pointerup', up)
      window.removeEventListener('pointercancel', up)
      window.removeEventListener('touchmove', noScroll)
      unlock()
      dragRef.current = null
      setDrag(null)
      if (!started) suppressClick.current = false
    }
    window.addEventListener('pointermove', move)
    window.addEventListener('pointerup', up)
    window.addEventListener('pointercancel', up)
    window.addEventListener('touchmove', noScroll, { passive: false })
  }
  const shapeRef = useRef<HTMLButtonElement>(null)
  const [shapeMore, setShapeMore] = useState(false)

  if (isInk(tool)) {
    const t = tool
    const o = opts.ink[t] ?? opts.ink.fountain
    const paletteKey = t === 'highlighter' ? 'highlighter' : 'ink'
    /** colours as they look on the page (invert colours flips ink, not the highlighter) */
    const show = (c: string) => (inverted && t !== 'highlighter' ? invertColor(c) : c)
    const palette = opts.palettes[paletteKey]
    const setInk = (patch: Partial<typeof o>) => set((x) => ({ ...x, ink: { ...x.ink, [t]: { ...(x.ink[t] ?? o), ...patch } } }))
    // the toolbar palette is the active set's colours: keep both in step
    const setPalette = (next: string[]) =>
      set((x) => ({
        ...x,
        palettes: { ...x.palettes, [paletteKey]: next },
        paletteSets: { ...x.paletteSets, [paletteKey]: x.paletteSets[paletteKey].map((ps) => (ps.id === x.activeSet[paletteKey] ? { ...ps, colors: next } : ps)) },
      }))
    const addColor = (hex: string, custom: boolean) => {
      const has = palette.some((c) => c.toLowerCase() === hex.toLowerCase())
      set((x) => {
        const next = has ? x.palettes[paletteKey] : [...x.palettes[paletteKey], hex]
        return {
          ...x,
          palettes: { ...x.palettes, [paletteKey]: next },
          paletteSets: { ...x.paletteSets, [paletteKey]: x.paletteSets[paletteKey].map((ps) => (ps.id === x.activeSet[paletteKey] ? { ...ps, colors: next } : ps)) },
          recentColors: custom ? [hex, ...x.recentColors.filter((c) => c.toLowerCase() !== hex.toLowerCase())] : x.recentColors,
        }
      })
      setInk({ color: hex })
    }
    const switchSet = (id: string, sets = opts.paletteSets[paletteKey]) => {
      const target = sets.find((ps) => ps.id === id)
      if (!target) return
      set((x) => ({
        ...x,
        paletteSets: { ...x.paletteSets, [paletteKey]: sets },
        activeSet: { ...x.activeSet, [paletteKey]: id },
        palettes: { ...x.palettes, [paletteKey]: target.colors },
      }))
      if (target.colors.length && !target.colors.includes(o.color)) setInk({ color: target.colors[0] })
    }
    commitOrder.current = (from, to) => setPalette(moveItem(palette, from, to))
    const shown = drag ? moveItem(palette, drag.from, drag.over) : palette
    const anchor =
      edit?.kind === 'size' ? anchorEls.current[`s${edit.slot}`] : edit?.kind === 'color' ? anchorEls.current[`c${edit.index}`] : edit?.kind === 'add' ? anchorEls.current.add : null
    const k = SLOT_SCALE(t)
    return (
      <div className={cx('flex items-center', v ? 'min-h-0 flex-col' : 'w-full')} data-testid="tool-options" aria-label={`${INK_LABEL[t]} options`}>
        {/* palette scrolls inside its own space if it grows */}
        <div
          ref={paletteRef}
          className={cx('no-scrollbar flex items-center', v ? 'max-h-[min(34vh,264px)] min-h-[72px] shrink flex-col overflow-y-auto overscroll-contain' : 'min-w-0 flex-1 overflow-x-auto')}
          data-testid="palette"
        >
          {shown.map((c, i) => (
            <button
              key={drag ? `d${i}` : c + i}
              ref={(el) => {
                anchorEls.current[`c${i}`] = el
              }}
              aria-label={`Colour ${c}`}
              aria-pressed={o.color === c}
              title={o.color === c ? 'Tap again to edit or remove · hold to move' : `${c} · hold to move`}
              onPointerDown={(e) => holdStart(e, i)}
              onClick={() => {
                if (suppressClick.current) {
                  suppressClick.current = false
                  return
                }
                if (o.color === c) {
                  setEdit({ kind: 'color', index: i })
                } else setInk({ color: c })
              }}
              onContextMenu={(e) => e.preventDefault()}
              className={cx('flex shrink-0 touch-manipulation items-center justify-center rounded-full select-none [-webkit-touch-callout:none]', v ? 'h-8 w-10' : 'h-10 w-8')}
              data-testid="palette-colour"
            >
              <span
                className={cx(
                  'block h-[22px] w-[22px] rounded-full border border-black/10 transition-transform',
                  o.color === c && 'scale-110 ring-2 ring-[var(--accent)] ring-offset-2 ring-offset-[var(--glass-solid)]',
                  drag && drag.over === i && 'scale-[1.35] shadow-lg',
                )}
                style={{ background: show(c) }}
              />
            </button>
          ))}
          <button
            ref={(el) => {
              anchorEls.current.add = el
            }}
            aria-label="Add colour"
            title="Colours, presets and palette sets"
            onClick={() => {
              setEdit({ kind: 'add' })
            }}
            className={cx('flex shrink-0 items-center justify-center rounded-full', v ? 'h-8 w-10' : 'h-10 w-8')}
            data-testid="add-colour"
          >
            <span className="flex h-[22px] w-[22px] items-center justify-center rounded-full" style={{ background: 'conic-gradient(red, yellow, lime, cyan, blue, magenta, red)' }}>
              <Plus size={13} color="#fff" strokeWidth={3} />
            </span>
          </button>
        </div>
        <ToolbarDivider />
        {o.sizes.map((sz, i) => {
          const active = o.size === sz
          return (
            <button
              key={i}
              ref={(el) => {
                anchorEls.current[`s${i}`] = el
              }}
              aria-label={`Size ${i + 1} (${sz.toFixed(1)})`}
              aria-pressed={active}
              title={active ? 'Tap again to adjust this size' : `Size ${sz.toFixed(1)}`}
              onClick={() => (active ? setEdit({ kind: 'size', slot: i }) : setInk({ size: sz }))}
              className={cx('glass-control flex shrink-0 items-center justify-center rounded-[12px]', v ? 'h-9 w-10' : 'h-10 w-9', active && 'bg-[var(--accent-soft)]')}
              data-testid={`size-slot-${i}`}
            >
              <span
                className="block rounded-full"
                style={{ background: show(o.color), width: Math.min(22, Math.max(3, sz * k)), height: Math.min(22, Math.max(3, sz * k)), opacity: t === 'highlighter' ? 0.55 : 1 }}
              />
            </button>
          )
        })}

        {t === 'highlighter' && (
          <GlassButton
            iconOnly
            size="sm"
            aria-label="Straight lines"
            title={opts.highlighterStraight ? 'Straight lines: on — a roughly straight swipe becomes a straight line' : 'Straight lines: off — highlight freehand'}
            icon={<StraightIcon />}
            active={opts.highlighterStraight}
            aria-pressed={opts.highlighterStraight}
            onClick={() => set((x) => ({ ...x, highlighterStraight: !x.highlighterStraight }))}
            data-testid="highlighter-straight"
          />
        )}
        <TbPopover anchor={anchor ?? null} open={!!edit && !!anchor} onClose={() => setEdit(null)} className={edit?.kind === 'add' || edit?.kind === 'color' ? 'w-[340px] p-3' : 'w-[290px] p-3'}>
          {edit?.kind === 'size' && (
            <div data-testid="size-editor">
              <div className="mb-2 flex items-center justify-between text-[13px] font-semibold">
                <span>Size {edit.slot + 1}</span>
                <span className="tabular-nums text-[var(--text-2)]">{o.sizes[edit.slot].toFixed(1)}</span>
              </div>
              <div className="mb-3 flex h-12 items-center justify-center rounded-[12px] bg-[var(--hover)]">
                <span className="block rounded-full" style={{ background: show(o.color), width: Math.max(2, o.sizes[edit.slot] * k * 1.4), height: Math.max(2, o.sizes[edit.slot] * k * 1.4), opacity: t === 'highlighter' ? 0.55 : 1 }} />
              </div>
              <input
                type="range"
                aria-label={`Adjust size ${edit.slot + 1}`}
                min={t === 'highlighter' ? 4 : 0.6}
                max={t === 'highlighter' ? 40 : t === 'brush' ? 24 : 14}
                step={0.1}
                value={o.sizes[edit.slot]}
                onChange={(e) => {
                  const v = Number(e.target.value)
                  const sizes = [...o.sizes] as [number, number, number]
                  sizes[edit.slot] = v
                  setInk({ sizes, size: v })
                }}
                className="w-full accent-[var(--accent)]"
              />
            </div>
          )}
          {edit?.kind === 'add' && (
            <PalettePanel
              palette={palette}
              sets={opts.paletteSets[paletteKey]}
              activeId={opts.activeSet[paletteKey]}
              recent={opts.recentColors}
              onRecentChange={(list) => set((x) => ({ ...x, recentColors: list }))}
              pinned={opts.pinnedPalettes[paletteKey] ?? []}
              onPinnedChange={(ids) => set((x) => ({ ...x, pinnedPalettes: { ...x.pinnedPalettes, [paletteKey]: ids } }))}
              highlighter={paletteKey === 'highlighter'}
              current={o.color}
              display={show}
              onAddColor={addColor}
              onSwitchSet={(id) => switchSet(id)}
              onSetsChange={(sets, id) => switchSet(id, sets)}
              presets={opts.presetColors}
              onPresetsChange={(list) => set((x) => ({ ...x, presetColors: list ?? [] }))}
              onEyedropper={() => {
                setEdit(null)
                requestEyedropper((hex) => addColor(hex, true))
              }}
            />
          )}
          {edit?.kind === 'color' && (
            <PalettePanel
              key={`edit-${edit.index}`}
              palette={palette}
              sets={opts.paletteSets[paletteKey]}
              activeId={opts.activeSet[paletteKey]}
              recent={opts.recentColors}
              onRecentChange={(list) => set((x) => ({ ...x, recentColors: list }))}
              pinned={opts.pinnedPalettes[paletteKey] ?? []}
              onPinnedChange={(ids) => set((x) => ({ ...x, pinnedPalettes: { ...x.pinnedPalettes, [paletteKey]: ids } }))}
              highlighter={paletteKey === 'highlighter'}
              current={o.color}
              display={show}
              onAddColor={addColor}
              onSwitchSet={(id) => {
                switchSet(id)
                setEdit(null)
              }}
              presets={opts.presetColors}
              onPresetsChange={(list) => set((x) => ({ ...x, presetColors: list ?? [] }))}
              onSetsChange={(sets, id) => {
                switchSet(id, sets)
                setEdit(null)
              }}
              onEyedropper={() => {
                const at = edit.index
                setEdit(null)
                requestEyedropper((hex) => {
                  setPalette(palette.map((c, j) => (j === at ? hex : c)))
                  set((x) => ({ ...x, recentColors: [hex, ...x.recentColors.filter((c) => c.toLowerCase() !== hex.toLowerCase())] }))
                  setInk({ color: hex })
                })
              }}
              editing={{
                color: palette[edit.index] ?? o.color,
                onReplace: (hex) => {
                  setPalette(palette.map((c, j) => (j === edit.index ? hex : c)))
                  if (!PRESET_COLORS.some((p) => p.toLowerCase() === hex.toLowerCase()))
                    set((x) => ({ ...x, recentColors: [hex, ...x.recentColors.filter((c) => c.toLowerCase() !== hex.toLowerCase())] }))
                  setInk({ color: hex })
                  setEdit(null)
                },
                onLive: (hex) => {
                  setPalette(palette.map((c, j) => (j === edit.index ? hex : c)))
                  setInk({ color: hex })
                },
                onRemove:
                  palette.length > 1
                    ? () => {
                        setPalette(palette.filter((_, j) => j !== edit.index))
                        setEdit(null)
                      }
                    : undefined,
              }}
            />
          )}
        </TbPopover>
      </div>
    )
  }
  if (tool === 'laser') {
    return (
      <div className="flex w-full items-center gap-2 px-1" data-testid="tool-options">
        <GlassSegmentedControl
          size="sm"
          label="Laser trail"
          value={opts.laser.mode}
          onChange={(mode) => set((x) => ({ ...x, laser: { mode } }))}
          options={[
            { value: 'fade', label: 'Fade' },
            { value: 'stay', label: 'Stay' },
          ]}
        />
        <span className="min-w-0 truncate text-[12px] text-[var(--text-2)]">{opts.laser.mode === 'stay' ? 'Stays while you keep pointing' : 'Fades as you go'} · {isAndroidApp ? 'Pen only' : 'Pencil only'}</span>
      </div>
    )
  }
  if (tool === 'eraser') {
    return (
      <div className="flex w-full items-center gap-1 px-1" data-testid="tool-options">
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
          className="mx-1 min-w-0 flex-1 accent-[var(--accent)]"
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
      <div className="flex w-full items-center" data-testid="tool-options">
        {kinds.map((k) => (
          <GlassButton key={k.k} iconOnly size="sm" aria-label={k.label} title={k.label} icon={k.icon} active={opts.shape.kind === k.k} onClick={() => set((x) => ({ ...x, shape: { ...x.shape, kind: k.k } }))} />
        ))}
        <button ref={shapeRef} aria-label="Shape colours" onClick={() => setShapeMore((m) => !m)} className="flex h-10 items-center gap-1 rounded-[12px] px-2 hover:bg-[var(--hover)]">
          <span className="block h-[22px] w-[22px] rounded-full border-[3px]" style={{ borderColor: opts.shape.stroke, background: opts.shape.fill || 'transparent' }} />
          <ChevronDown size={14} />
        </button>
        <TbPopover anchor={shapeRef.current} open={shapeMore} onClose={() => setShapeMore(false)} className="w-[270px] p-3">
          <div className="mb-1 text-[12px] font-semibold text-[var(--text-2)]">Stroke</div>
          <ColorSwatches value={opts.shape.stroke} onChange={(c) => set((x) => ({ ...x, shape: { ...x.shape, stroke: c } }))} />
          <div className="mt-3 mb-1 text-[12px] font-semibold text-[var(--text-2)]">Fill</div>
          <ColorSwatches allowNone value={opts.shape.fill} onChange={(c) => set((x) => ({ ...x, shape: { ...x.shape, fill: c } }))} />
          <div className="mt-3 mb-1 text-[12px] font-semibold text-[var(--text-2)]">Line width</div>
          <input type="range" min={1} max={12} value={opts.shape.strokeWidth} onChange={(e) => set((x) => ({ ...x, shape: { ...x.shape, strokeWidth: Number(e.target.value) } }))} className="w-full accent-[var(--accent)]" />
          <div className="mt-3 mb-1 flex items-center justify-between text-[12px] font-semibold text-[var(--text-2)]">
            <span>Rectangle corners</span>
            <span className="tabular-nums">{(opts.shape.radius ?? 6) === 0 ? 'Square' : Math.round(opts.shape.radius ?? 6)}</span>
          </div>
          <input
            type="range"
            min={0}
            max={60}
            aria-label="Rectangle corners"
            value={opts.shape.radius ?? 6}
            onChange={(e) => set((x) => ({ ...x, shape: { ...x.shape, radius: Number(e.target.value) } }))}
            className="w-full accent-[var(--accent)]"
          />
          <p className="mt-1 text-[11px] text-[var(--text-3)]">Also used when a drawn box turns into a rectangle.</p>
        </TbPopover>
      </div>
    )
  }
  if (tool === 'text') {
    const variants: Array<{ value: TextVariant; label: string }> = [
      { value: 'text', label: 'Text' },
      { value: 'heading', label: 'Head' },
      { value: 'sticky', label: 'Sticky' },
      { value: 'callout', label: 'Callout' },
      { value: 'checklist', label: '☑︎' },
    ]
    const setText = (patch: Partial<typeof opts.text>) => {
      set((x) => ({ ...x, text: { ...x.text, ...patch } }))
      // Also restyle any selected / currently edited text boxes (Goodnotes behaviour).
      const st = store.getState()
      const ids = new Set([...st.selection, ...(st.editingTextId ? [st.editingTextId] : [])])
      const updates = [...ids]
        .map((id) => st.objects[id])
        .filter((o): o is Extract<CanvasObject, { type: 'text' }> => o?.type === 'text')
        .map((o) => {
          const data = { ...o.data, ...(patch.font ? { font: patch.font } : {}), ...(patch.fontSize ? { fontSize: patch.fontSize } : {}) }
          return { ...o, data, height: measureTextHeight(data, o.width) }
        })
      if (updates.length && (patch.font || patch.fontSize)) st.commit(updates)
    }
    return (
      <div className="no-scrollbar flex w-full items-center gap-1 overflow-x-auto px-1" data-testid="tool-options">
        <select
          aria-label="Font"
          value={opts.text.font}
          onChange={(e) => setText({ font: e.target.value as FontKey })}
          className="field h-9 min-h-9 w-[120px] shrink-0 py-0 text-[13px]"
          style={{ fontFamily: fontStack(opts.text.font) }}
        >
          {(Object.keys(FONTS) as FontKey[]).map((f) => (
            <option key={f} value={f}>
              {FONTS[f].label}
            </option>
          ))}
        </select>
        <div className="flex shrink-0 items-center rounded-[10px] bg-[var(--hover)]">
          <button aria-label="Smaller text" className="h-9 w-8 text-[15px] font-semibold" onClick={() => setText({ fontSize: Math.max(8, opts.text.fontSize - 2) })}>
            −
          </button>
          <span className="w-7 text-center text-[13px] tabular-nums" data-testid="text-size">
            {opts.text.fontSize}
          </span>
          <button aria-label="Larger text" className="h-9 w-8 text-[15px] font-semibold" onClick={() => setText({ fontSize: Math.min(120, opts.text.fontSize + 2) })}>
            +
          </button>
        </div>
        <GlassSegmentedControl size="sm" label="Text style" value={opts.text.variant} onChange={(variant) => setText({ variant })} options={variants} />
      </div>
    )
  }
  const hint = tool === 'connector' ? 'Tap one object, then another' : tool === 'lasso' ? 'Circle items to select them' : tool === 'hand' ? 'Drag to move around' : 'Tap to select · drag to move'
  return (
    <div className="flex w-full items-center px-2" data-testid="tool-options">
      <span className="truncate text-[12px] text-[var(--text-2)]">{hint}</span>
    </div>
  )
}

/* --------------------------- Selection bar ---------------------------- */

export function SelectionBar({ store, onInspector, inspectorOpen, onScreenshot }: { store: EditorStore; onInspector: () => void; inspectorOpen: boolean; onScreenshot?: () => void }) {
  const selection = useStore(store, (s) => s.selection)
  const objects = useStore(store, (s) => s.objects)
  const tool = useStore(store, (s) => s.tool)
  const editing = useStore(store, (s) => s.editingTextId)
  const area = useStore(store, (s) => s.captureArea)
  const sel = selection.map((id) => objects[id]).filter(Boolean) as CanvasObject[]
  if (editing || (tool !== 'select' && tool !== 'lasso')) return null
  const shotBtn = area && onScreenshot && (
    <GlassButton size="sm" icon={<Camera size={18} />} aria-label="Screenshot" title="Screenshot this area" onClick={onScreenshot} data-testid="screenshot-area">
      Screenshot
    </GlassButton>
  )
  if (!sel.length) {
    // circled an area with nothing in it (e.g. PDF text): Screenshot only
    if (!shotBtn) return null
    return (
      <GlassToolbar className="anim-pop" aria-label="Selection actions">
        {shotBtn}
      </GlassToolbar>
    )
  }
  const locked = sel.every((o) => o.locked)
  const grouped = sel.some((o) => o.groupId)
  return (
    <GlassToolbar className="anim-pop" aria-label="Selection actions">
      <span className="px-2 text-[13px] font-medium text-[var(--text-2)] tabular-nums">{sel.length} selected</span>
      <ToolbarDivider />
      {shotBtn}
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
            'Font',
            <select
              aria-label="Font"
              className="field w-full"
              value={first.data.font ?? 'sans'}
              style={{ fontFamily: fontStack(first.data.font) }}
              onChange={(e) => {
                const font = e.target.value as FontKey
                commit((o) => (o.type === 'text' ? { ...o, data: { ...o.data, font }, height: measureTextHeight({ ...o.data, font }, o.width) } : null))
              }}
            >
              {(Object.keys(FONTS) as FontKey[]).map((f) => (
                <option key={f} value={f}>
                  {FONTS[f].label}
                </option>
              ))}
            </select>,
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
                aria-label="Italic"
                active={!!first.data.italic}
                icon={<Italic size={16} />}
                onClick={() => commit((o) => (o.type === 'text' ? { ...o, data: { ...o.data, italic: !o.data.italic }, height: measureTextHeight({ ...o.data, italic: !o.data.italic }, o.width) } : null))}
              />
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
    <div className="glass glass-lg flex h-12 items-center gap-0.5 rounded-[18px] px-1" aria-label="Zoom" role="toolbar" data-testid="zoom-controls">
      <GlassButton iconOnly size="sm" aria-label="Zoom out" icon={<ZoomOut size={17} />} onClick={onZoomOut} />
      <button onClick={onReset} className="glass-control h-9 min-w-12 rounded-[10px] px-1 text-[12px] font-semibold tabular-nums" title="Reset to 100%">
        {Math.round(scale * 100)}%
      </button>
      <GlassButton iconOnly size="sm" aria-label="Zoom in" icon={<ZoomIn size={17} />} onClick={onZoomIn} />
      <GlassButton iconOnly size="sm" aria-label="Zoom to fit" title="Zoom to fit (⇧1)" icon={<Maximize size={16} />} onClick={onFit} />
      {onSelection && <GlassButton iconOnly size="sm" aria-label="Zoom to selection" title="Zoom to selection (⇧2)" icon={<Scan size={16} />} onClick={onSelection} />}
      {onMinimap && <GlassButton iconOnly size="sm" aria-label="Minimap" title="Minimap" icon={<MapIcon size={16} />} active={minimapOn} onClick={onMinimap} />}
    </div>
  )
}

function moveItem<T>(list: T[], from: number, to: number): T[] {
  const next = [...list]
  const [it] = next.splice(from, 1)
  next.splice(to, 0, it)
  return next
}
