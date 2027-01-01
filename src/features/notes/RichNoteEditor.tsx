/* Notes like the iPad Notes app: the first line is the title, then type — or write.
 * Aa styles (Title / Heading / Subheading / Body / Monospaced), bold-italic-underline-strike,
 * bulleted / numbered lists, tap-to-tick checklists, tables, indent;
 * Markup: handwrite anywhere on the note, or in drawing boxes between paragraphs. */
import { isAndroidApp } from '../../native'
import { useEffect, useMemo, useRef, useState } from 'react'
import { EditorContent, useEditor, useEditorState, type Editor } from '@tiptap/react'
import StarterKit from '@tiptap/starter-kit'
import { TaskItem, TaskList } from '@tiptap/extension-list'
import { TableKit } from '@tiptap/extension-table'
import { Placeholder } from '@tiptap/extensions'
import { marked } from 'marked'
import { closeHistory } from '@tiptap/pm/history'
import { Bold, Italic, Underline, Strikethrough, List, ListOrdered, ListChecks, Table2, IndentIncrease, IndentDecrease, Rows3, Columns3, Trash2, PenLine, Pencil, Highlighter, Eraser, Undo2, Redo2, SquarePen, LassoSelect } from 'lucide-react'
import { GlassButton, GlassPopover } from '../../components/glass'
import { cx } from '../../lib/util'
import type { Note, StrokeData } from '../../db/types'
import { Drawing, NoteDocument, NoteImage } from './noteNodes'
import { InkSurface, inkBottom, notePalettes, useNoteInk, type NoteInkTool } from './noteInk'

const esc = (s: string) => s.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;')

/** older notes were Markdown with a separate title: turn them into the typed-note format once */
export function noteHtml(n: Pick<Note, 'title' | 'body' | 'html'>): string {
  if (n.html) return n.html
  const head = `<h1>${esc(n.title ?? '')}</h1>`
  if (!n.body?.trim()) return head
  const html = marked.parse(n.body, { async: false, gfm: true, breaks: true }) as string
  // Markdown checkboxes → checklist items
  const doc = new DOMParser().parseFromString(`<div>${html}</div>`, 'text/html')
  doc.querySelectorAll('li').forEach((li) => {
    const box = li.querySelector(':scope > input[type=checkbox], :scope > p > input[type=checkbox]')
    if (!box) return
    const ul = li.parentElement
    if (ul) ul.setAttribute('data-type', 'taskList')
    li.setAttribute('data-type', 'taskItem')
    li.setAttribute('data-checked', String((box as HTMLInputElement).checked))
    box.remove()
  })
  return head + (doc.body.firstElementChild?.innerHTML ?? '')
}

/** title (first line) and plain text of the rest — for the list, search and note cards on boards */
function summarize(ed: Editor): { title: string; body: string } {
  const lines: string[] = []
  ed.state.doc.forEach((node) => {
    if (node.type.name === 'bulletList' || node.type.name === 'orderedList' || node.type.name === 'taskList') {
      node.forEach((item, _o, i) => {
        const mark = node.type.name === 'taskList' ? (item.attrs.checked ? '☑ ' : '☐ ') : node.type.name === 'orderedList' ? `${i + 1}. ` : '• '
        lines.push(mark + item.textContent)
      })
    } else lines.push(node.textContent)
  })
  const title = (lines.shift() ?? '').trim()
  return { title, body: lines.join('\n').replace(/\n{3,}/g, '\n\n').trim() }
}

type Style = 'title' | 'heading' | 'subheading' | 'body' | 'mono'
const STYLES: Array<{ id: Style; label: string; cls: string }> = [
  { id: 'title', label: 'Title', cls: 'text-[22px] font-bold' },
  { id: 'heading', label: 'Heading', cls: 'text-[18px] font-bold' },
  { id: 'subheading', label: 'Subheading', cls: 'text-[16px] font-semibold' },
  { id: 'body', label: 'Body', cls: 'text-[15px]' },
  { id: 'mono', label: 'Monospaced', cls: 'font-mono text-[14px]' },
]

function currentStyle(ed: Editor): Style {
  if (ed.isActive('heading', { level: 1 })) return 'title'
  if (ed.isActive('heading', { level: 2 })) return 'heading'
  if (ed.isActive('heading', { level: 3 })) return 'subheading'
  if (ed.isActive('codeBlock')) return 'mono'
  return 'body'
}
function applyStyle(ed: Editor, s: Style) {
  const c = ed.chain().focus()
  if (s === 'title') c.setHeading({ level: 1 }).run()
  else if (s === 'heading') c.setHeading({ level: 2 }).run()
  else if (s === 'subheading') c.setHeading({ level: 3 }).run()
  else if (s === 'mono') c.setCodeBlock().run()
  else c.setParagraph().run()
}

export interface NotePatch {
  html: string
  title: string
  body: string
  ink: StrokeData[]
}

const INIT = 'orbit-note-init'

export function RichNoteEditor({ note, onChange }: { note: Note; onChange: (patch: NotePatch) => void }) {
  const changeRef = useRef(onChange)
  changeRef.current = onChange
  /** what this device has written recently — anything else arriving means another device edited the note
   *  (older saves of our own come back from the database too, a moment later; those are ignored) */
  const mine = useRef<string[]>([])
  const remember = (html: string, ink: string) => {
    mine.current.push(html + '\u0000' + ink)
    if (mine.current.length > 40) mine.current.shift()
  }
  const editor = useEditor({
    extensions: [
      StarterKit.configure({ document: false, heading: { levels: [1, 2, 3] }, link: { openOnClick: true, autolink: true } }),
      NoteDocument,
      Drawing,
      NoteImage,
      TaskList,
      TaskItem.configure({ nested: true }),
      TableKit.configure({ table: { resizable: false } }),
      Placeholder.configure({ placeholder: ({ pos }) => (pos === 0 ? 'Title' : 'Start typing…'), showOnlyCurrent: false }),
    ],
    content: noteHtml(note),
    autofocus: !note.title && !note.body && !note.ink?.length ? 'end' : false,
    editorProps: { attributes: { class: 'note-rich', 'aria-label': 'Note', 'data-testid': 'note-editor' } },
    onUpdate: ({ editor: ed, transaction }) => {
      if (transaction.getMeta(INIT)) return
      const html = ed.getHTML()
      const ink = (ed.state.doc.attrs.ink ?? []) as StrokeData[]
      remember(html, JSON.stringify(ink))
      changeRef.current({ html, ink, ...summarize(ed) })
    },
  })
  // the note's handwriting goes onto the document (after mount: node views can't update mid-render)
  useEffect(() => {
    if (!editor) return
    const t = setTimeout(() => {
      if (editor.isDestroyed) return
      editor.view.dispatch(editor.state.tr.setDocAttribute('ink', note.ink ?? []).setMeta('addToHistory', false).setMeta(INIT, true))
    })
    remember(note.html ?? '', JSON.stringify(note.ink ?? []))
    return () => clearTimeout(t)
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [editor])
  // live notes: another device changed this note — show it (unless you're typing here right now)
  useEffect(() => {
    if (!editor || editor.isDestroyed || !note.html) return
    const ink = JSON.stringify(note.ink ?? [])
    if (mine.current.includes(note.html + '\u0000' + ink)) return
    const cur = editor.getHTML()
    // typing here right now: keep your text; only take the other device's ink
    if (editor.isFocused && note.html !== cur) return
    remember(note.html, ink)
    const sel = editor.state.selection
    // not an undo step: undo should take back your own changes, not another device's
    editor.chain().setMeta('addToHistory', false).setContent(note.html, { emitUpdate: false }).run()
    const tr = editor.state.tr.setDocAttribute('ink', note.ink ?? []).setMeta('addToHistory', false).setMeta(INIT, true)
    try {
      tr.setSelection(sel.map(tr.doc, tr.mapping))
    } catch {
      /* selection no longer fits */
    }
    editor.view.dispatch(tr)
  }, [editor, note.html, note.ink])
  useEffect(() => () => useNoteInk.getState().set({ on: false }), [])
  const ink = useEditorState({ editor, selector: ({ editor: ed }) => ((ed?.state.doc.attrs.ink ?? []) as StrokeData[]) }) ?? []
  const markup = useNoteInk((s) => s.on)
  if (!editor) return null
  // every stroke is its own undo step
  const setInk = (next: StrokeData[]) => editor.view.dispatch(closeHistory(editor.state.tr.setDocAttribute('ink', next)))
  return (
    <div className="flex min-h-0 flex-1 flex-col">
      <FormatBar editor={editor} />
      {markup && <InkBar editor={editor} />}
      <div className="scroll-y min-h-[300px] flex-1" onClick={(e) => !markup && e.target === e.currentTarget && editor.chain().focus('end').run()}>
        <div className="relative mx-auto w-full max-w-[760px] px-1" style={{ minHeight: Math.max(300, inkBottom(ink) + 120) }}>
          <EditorContent editor={editor} />
          {/* write anywhere: ink on top of the text; only catches the Pencil while Markup is on */}
          <InkSurface testid="note-ink" strokes={ink} onChange={setInk} onUndo={() => editor.commands.undo()} onRedo={() => editor.commands.redo()} className={cx('absolute inset-0 z-[1]', !markup && 'pointer-events-none')} />
        </div>
      </div>
    </div>
  )
}

const INK_TOOLS: Array<{ id: NoteInkTool; label: string; icon: React.ReactNode }> = [
  { id: 'pen', label: 'Pen', icon: <PenLine size={18} /> },
  { id: 'pencil', label: 'Pencil', icon: <Pencil size={18} /> },
  { id: 'highlighter', label: 'Highlighter', icon: <Highlighter size={18} /> },
  { id: 'eraser', label: 'Eraser', icon: <Eraser size={18} /> },
  { id: 'lasso', label: 'Lasso (select to delete)', icon: <LassoSelect size={18} /> },
]
const SIZES: Record<Exclude<NoteInkTool, 'eraser' | 'lasso'>, number[]> = { pen: [1.6, 2.4, 4], pencil: [1.4, 2, 3.2], highlighter: [10, 16, 24] }

function InkBar({ editor }: { editor: Editor }) {
  const ink = useNoteInk()
  const palettes = useMemo(notePalettes, [])
  const hl = ink.tool === 'highlighter'
  const colors = hl ? palettes.highlighter : palettes.ink
  const cur = hl ? ink.color.highlighter : ink.color.ink
  const undo = useEditorState({ editor, selector: ({ editor: ed }) => ({ can: ed.can().undo(), redo: ed.can().redo() }) })
  return (
    <div className="mb-2 flex items-center gap-1 rounded-[14px] bg-[var(--accent-soft)] p-1" role="toolbar" aria-label="Markup" data-testid="note-ink-bar">
      {/* undo / redo / Done stay in view; the tools and colours scroll if there are many */}
      <div className="no-scrollbar flex min-w-0 flex-1 items-center gap-1 overflow-x-auto">
      {INK_TOOLS.map((t) => (
        <GlassButton key={t.id} iconOnly size="sm" aria-label={t.label} title={t.label} icon={t.icon} active={ink.tool === t.id} aria-pressed={ink.tool === t.id} onClick={() => ink.set({ tool: t.id })} />
      ))}
      <span className="mx-1 h-5 w-px shrink-0 bg-[var(--separator)]" />
      {ink.tool !== 'eraser' && ink.tool !== 'lasso' && (
        <>
          {colors.map((c) => (
            <button
              key={c}
              aria-label={`Colour ${c}`}
              aria-pressed={c === cur}
              onClick={() => ink.set({ color: { ...ink.color, [hl ? 'highlighter' : 'ink']: c } })}
              className={cx('h-7 w-7 shrink-0 rounded-full border-2', c === cur ? 'border-[var(--accent)]' : 'border-transparent')}
              style={{ background: c, boxShadow: 'inset 0 0 0 1px rgba(0,0,0,0.15)' }}
            />
          ))}
          <span className="mx-1 h-5 w-px shrink-0 bg-[var(--separator)]" />
          {SIZES[ink.tool].map((z) => (
            <button
              key={z}
              aria-label={`Size ${z}`}
              aria-pressed={ink.size[ink.tool as 'pen'] === z}
              onClick={() => ink.set({ size: { ...ink.size, [ink.tool]: z } })}
              className={cx('flex h-8 w-8 shrink-0 items-center justify-center rounded-full', ink.size[ink.tool as 'pen'] === z && 'bg-[var(--hover)]')}
            >
              <span className="rounded-full bg-[var(--text)]" style={{ width: Math.min(18, 3 + z * (hl ? 0.6 : 2)), height: Math.min(18, 3 + z * (hl ? 0.6 : 2)) }} />
            </button>
          ))}
        </>
      )}
      </div>
      <span className="mx-1 h-5 w-px shrink-0 bg-[var(--separator)]" />
      <GlassButton iconOnly size="sm" aria-label="Undo" icon={<Undo2 size={17} />} disabled={!undo?.can} onClick={() => editor.commands.undo()} />
      <GlassButton iconOnly size="sm" aria-label="Redo" icon={<Redo2 size={17} />} disabled={!undo?.redo} onClick={() => editor.commands.redo()} />
      <GlassButton size="sm" variant="primary" className="shrink-0" onClick={() => ink.set({ on: false })}>
        Done
      </GlassButton>
    </div>
  )
}

function FormatBar({ editor }: { editor: Editor }) {
  const st = useEditorState({
    editor,
    selector: ({ editor: ed }) => ({
      style: currentStyle(ed),
      bold: ed.isActive('bold'),
      italic: ed.isActive('italic'),
      underline: ed.isActive('underline'),
      strike: ed.isActive('strike'),
      bullet: ed.isActive('bulletList'),
      ordered: ed.isActive('orderedList'),
      task: ed.isActive('taskList'),
      table: ed.isActive('table'),
      inList: ed.isActive('listItem') || ed.isActive('taskItem'),
    }),
  })
  const styleRef = useRef<HTMLButtonElement>(null)
  const [stylesOpen, setStylesOpen] = useState(false)
  const item = ed('listItem')
  function ed(name: string) {
    return editor.isActive('taskItem') ? 'taskItem' : name
  }
  const b = (label: string, icon: React.ReactNode, active: boolean, run: () => void, testid?: string) => (
    <GlassButton iconOnly size="sm" aria-label={label} title={label} icon={icon} active={active} aria-pressed={active} onMouseDown={(e) => e.preventDefault()} onClick={run} data-testid={testid} />
  )
  return (
    <div className="no-scrollbar sticky top-0 z-10 mb-2 flex items-center gap-0.5 overflow-x-auto rounded-[14px] bg-[var(--hover)] p-1" role="toolbar" aria-label="Text formatting" data-testid="note-format-bar">
      <button
        ref={styleRef}
        onMouseDown={(e) => e.preventDefault()}
        onClick={() => setStylesOpen((o) => !o)}
        className="glass-control flex h-9 shrink-0 items-center gap-1 rounded-[10px] px-2.5 text-[14px] font-semibold"
        aria-label={`Text style: ${STYLES.find((s) => s.id === st.style)?.label}`}
        data-testid="note-style"
      >
        Aa <span className="text-[12px] font-normal text-[var(--text-2)]">{STYLES.find((s) => s.id === st.style)?.label}</span>
      </button>
      <GlassPopover anchor={styleRef.current} open={stylesOpen} onClose={() => setStylesOpen(false)} className="w-56">
        {STYLES.map((s) => (
          <button
            key={s.id}
            onMouseDown={(e) => e.preventDefault()}
            onClick={() => {
              applyStyle(editor, s.id)
              setStylesOpen(false)
            }}
            className={cx('flex min-h-11 w-full items-center rounded-[12px] px-3 text-left hover:bg-[var(--hover)]', st.style === s.id && 'bg-[var(--accent-soft)]', s.cls)}
          >
            {s.label}
          </button>
        ))}
      </GlassPopover>
      <MarkupButton />
      <span className="mx-1 h-5 w-px shrink-0 bg-[var(--separator)]" />
      {b('Bold', <Bold size={17} />, st.bold, () => editor.chain().focus().toggleBold().run())}
      {b('Italic', <Italic size={17} />, st.italic, () => editor.chain().focus().toggleItalic().run())}
      {b('Underline', <Underline size={17} />, st.underline, () => editor.chain().focus().toggleUnderline().run())}
      {b('Strikethrough', <Strikethrough size={17} />, st.strike, () => editor.chain().focus().toggleStrike().run())}
      <span className="mx-1 h-5 w-px shrink-0 bg-[var(--separator)]" />
      {b('Checklist', <ListChecks size={18} />, st.task, () => editor.chain().focus().toggleTaskList().run(), 'note-checklist')}
      {b('Bulleted list', <List size={18} />, st.bullet, () => editor.chain().focus().toggleBulletList().run())}
      {b('Numbered list', <ListOrdered size={18} />, st.ordered, () => editor.chain().focus().toggleOrderedList().run())}
      {st.inList && b('Indent', <IndentIncrease size={17} />, false, () => editor.chain().focus().sinkListItem(item).run())}
      {st.inList && b('Outdent', <IndentDecrease size={17} />, false, () => editor.chain().focus().liftListItem(item).run())}
      <span className="mx-1 h-5 w-px shrink-0 bg-[var(--separator)]" />
      {b('Table', <Table2 size={17} />, st.table, () => (st.table ? undefined : editor.chain().focus().insertTable({ rows: 3, cols: 3, withHeaderRow: false }).run()), 'note-table')}
      {b('Add drawing', <SquarePen size={17} />, false, () => {
        editor.chain().focus().insertDrawing().run()
        useNoteInk.getState().set({ on: true })
      }, 'note-add-drawing')}
      {st.table && (
        <>
          {b('Add row', <Rows3 size={17} />, false, () => editor.chain().focus().addRowAfter().run())}
          {b('Add column', <Columns3 size={17} />, false, () => editor.chain().focus().addColumnAfter().run())}
          {b('Delete table', <Trash2 size={17} />, false, () => editor.chain().focus().deleteTable().run())}
        </>
      )}
    </div>
  )
}

function MarkupButton() {
  const on = useNoteInk((x) => x.on)
  const set = useNoteInk((x) => x.set)
  return (
    <GlassButton size="sm" className="shrink-0" icon={<PenLine size={17} />} active={on} aria-pressed={on} aria-label="Markup (handwriting)" title={isAndroidApp ? 'Write with the S Pen anywhere on the note' : 'Write with Pencil anywhere on the note'} onMouseDown={(e) => e.preventDefault()} onClick={() => set({ on: !on })} data-testid="note-markup">
      Markup
    </GlassButton>
  )
}
