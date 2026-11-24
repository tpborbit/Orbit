/* TipTap pieces for handwriting in notes:
 *  - NoteDocument: the note's write-anywhere ink lives on the document itself, so ink and typing
 *    share one undo history
 *  - Drawing: a sketch box between paragraphs (resizable height) */
import { useRef } from 'react'
import { Node, mergeAttributes } from '@tiptap/core'
import Document from '@tiptap/extension-document'
import { NodeViewWrapper, ReactNodeViewRenderer, type ReactNodeViewProps } from '@tiptap/react'
import { Trash2 } from 'lucide-react'
import { closeHistory } from '@tiptap/pm/history'
import type { StrokeData } from '../../db/types'
import { InkSurface, useNoteInk } from './noteInk'
import { useFileImage } from '../../canvas/media'

export const NoteDocument = Document.extend({
  addAttributes() {
    return { ink: { default: [] as StrokeData[] } }
  },
})

const parseStrokes = (v: string | null): StrokeData[] => {
  try {
    const a = JSON.parse(v || '[]')
    return Array.isArray(a) ? a : []
  } catch {
    return []
  }
}

declare module '@tiptap/core' {
  interface Commands<ReturnType> {
    drawing: { insertDrawing: () => ReturnType }
  }
}

export const Drawing = Node.create({
  name: 'drawing',
  group: 'block',
  atom: true,
  draggable: true,
  selectable: true,
  addAttributes() {
    return {
      strokes: {
        default: [] as StrokeData[],
        parseHTML: (el) => parseStrokes(el.getAttribute('data-strokes')),
        renderHTML: (a) => ({ 'data-strokes': JSON.stringify(a.strokes ?? []) }),
      },
      height: {
        default: 260,
        parseHTML: (el) => Number(el.getAttribute('data-height')) || 260,
        renderHTML: (a) => ({ 'data-height': String(a.height) }),
      },
    }
  },
  parseHTML: () => [{ tag: 'div[data-type="drawing"]' }],
  renderHTML: ({ HTMLAttributes }) => ['div', mergeAttributes(HTMLAttributes, { 'data-type': 'drawing' })],
  addNodeView() {
    return ReactNodeViewRenderer(DrawingView)
  },
  addCommands() {
    return {
      insertDrawing:
        () =>
        ({ chain, state }) => {
          // always a full-width box: placed after the current paragraph / list / table, not inside it
          const { $from } = state.selection
          const at = $from.depth ? $from.after(1) : $from.pos
          return chain()
            .insertContentAt(at, [{ type: 'drawing' }, { type: 'paragraph' }])
            .run()
        },
    }
  },
})

function DrawingView({ node, editor, getPos, updateAttributes, deleteNode, selected }: ReactNodeViewProps) {
  const on = useNoteInk((s) => s.on)
  const set = useNoteInk((s) => s.set)
  const strokes = (node.attrs.strokes ?? []) as StrokeData[]
  const height = node.attrs.height as number
  const drag = useRef<{ y: number; h: number } | null>(null)
  return (
    <NodeViewWrapper className="note-drawing my-2" data-drag-handle="" contentEditable={false}>
      <div
        className={`relative z-[2] overflow-hidden rounded-[14px] border bg-[var(--surface-2,rgba(127,127,127,0.06))] ${selected ? 'border-[var(--accent)]' : 'border-[var(--separator)]'}`}
        style={{ height }}
        onDoubleClick={() => !on && set({ on: true })}
      >
        <InkSurface testid="note-drawing" strokes={strokes} onChange={(next) => {
            // every stroke is its own undo step (fast writing isn't undone in one go)
            const pos = getPos()
            if (typeof pos !== 'number') return
            editor.view.dispatch(closeHistory(editor.state.tr.setNodeAttribute(pos, 'strokes', next)))
          }} className="absolute inset-0" />
        {!strokes.length && !on && <div className="pointer-events-none absolute inset-0 flex items-center justify-center text-[13px] text-[var(--text-3)]">Drawing — tap ✎ Markup to draw</div>}
        <button
          type="button"
          aria-label="Delete drawing"
          onClick={() => deleteNode()}
          className="absolute top-1.5 right-1.5 rounded-full bg-[var(--glass-bg,rgba(255,255,255,0.7))] p-1.5 text-[var(--danger)] opacity-70 hover:opacity-100"
        >
          <Trash2 size={14} />
        </button>
        <div
          role="separator"
          aria-label="Resize drawing"
          className="absolute right-0 bottom-0 left-0 flex h-4 cursor-ns-resize touch-none items-center justify-center"
          onPointerDown={(e) => {
            e.preventDefault()
            e.stopPropagation()
            e.currentTarget.setPointerCapture(e.pointerId)
            drag.current = { y: e.clientY, h: height }
          }}
          onPointerMove={(e) => {
            if (!drag.current) return
            updateAttributes({ height: Math.round(Math.max(120, Math.min(1600, drag.current.h + e.clientY - drag.current.y))) })
          }}
          onPointerUp={() => (drag.current = null)}
        >
          <span className="h-1 w-10 rounded-full bg-[var(--text-3)] opacity-50" />
        </div>
      </div>
    </NodeViewWrapper>
  )
}

/* ---- pictures in notes (e.g. a screenshot from a notebook). The picture is an Orbit file, so it
 * syncs like images on pages; the note only keeps its id. ---- */

declare module '@tiptap/core' {
  interface Commands<ReturnType> {
    noteImage: { insertNoteImage: (fileId: string) => ReturnType }
  }
}

export const NoteImage = Node.create({
  name: 'noteImage',
  group: 'block',
  atom: true,
  draggable: true,
  selectable: true,
  addAttributes() {
    return {
      fileId: { default: null, parseHTML: (el) => el.getAttribute('data-file-id'), renderHTML: (a) => ({ 'data-file-id': a.fileId }) },
    }
  },
  parseHTML: () => [{ tag: 'img[data-file-id]' }],
  renderHTML: ({ HTMLAttributes }) => ['img', mergeAttributes(HTMLAttributes, { alt: 'Picture' })],
  addNodeView() {
    return ReactNodeViewRenderer(NoteImageView)
  },
  addCommands() {
    return {
      insertNoteImage:
        (fileId) =>
        ({ chain }) =>
          chain()
            .insertContent([{ type: 'noteImage', attrs: { fileId } }, { type: 'paragraph' }])
            .run(),
    }
  },
})

function NoteImageView({ node, deleteNode, selected, editor, getPos }: ReactNodeViewProps) {
  const { img, error } = useFileImage(node.attrs.fileId as string)
  const markup = useNoteInk((st) => st.on)
  // tap a picture to pick it (iPad has no hover); its delete button then shows
  const pick = () => {
    const pos = getPos()
    if (typeof pos === 'number') editor.commands.setNodeSelection(pos)
  }
  return (
    <NodeViewWrapper className="note-image relative my-2" data-drag-handle="" contentEditable={false} data-testid="note-image">
      {img ? (
        <img src={img.src} alt="Picture" draggable={false} onClick={pick} className={`max-h-[70vh] max-w-full rounded-[10px] ${selected ? 'outline-2 outline-[var(--accent)]' : ''}`} />
      ) : (
        <div className="flex h-24 items-center justify-center rounded-[10px] bg-[var(--hover)] text-[13px] text-[var(--text-3)]">{error ? 'Picture not on this device yet' : 'Loading picture…'}</div>
      )}
      {(selected || markup) && (
        <button type="button" aria-label="Delete picture" onPointerDown={(e) => e.stopPropagation()} onClick={() => deleteNode()} className="absolute top-1.5 right-1.5 z-[2] rounded-full bg-[var(--glass-bg,rgba(255,255,255,0.8))] p-1.5 text-[var(--danger)]">
          <Trash2 size={14} />
        </button>
      )}
    </NodeViewWrapper>
  )
}

/** add a picture to the end of a saved note (from outside the editor) */
export function appendImageHtml(html: string, fileId: string): string {
  return html + `<img data-file-id="${fileId}" alt="Picture"><p></p>`
}
