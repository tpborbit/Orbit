import { useEffect, useLayoutEffect, useRef, useState } from 'react'
import type { CanvasObject, ChecklistItem, Viewport } from '../db/types'
import type { EditorStore } from './store'
import type { Surface } from './surface'
import { LINE_HEIGHT, TEXT_PAD, fontStack, measureTextHeight } from './text'
import { newId } from '../lib/util'

/**
 * DOM textarea over a text object while editing. Living outside the canvas means
 * typing, selection and IME (incl. Thai) behave natively and never drag the canvas.
 */
export function TextEditOverlay({
  store,
  object,
  surface,
  view,
}: {
  store: EditorStore
  object: Extract<CanvasObject, { type: 'text' }>
  surface: Surface
  view: Viewport
}) {
  const ref = useRef<HTMLTextAreaElement>(null)
  const isChecklist = object.data.variant === 'checklist'
  const [value, setValue] = useState(() => (isChecklist ? (object.data.items ?? []).map((i) => i.text).join('\n') : object.data.text))
  const done = useRef(false)

  useEffect(() => {
    const t = setTimeout(() => {
      ref.current?.focus()
      const len = ref.current?.value.length ?? 0
      ref.current?.setSelectionRange(len, len)
    }, 20)
    return () => clearTimeout(t)
  }, [])

  useLayoutEffect(() => {
    const el = ref.current
    if (!el) return
    el.style.height = '0px'
    el.style.height = el.scrollHeight + 'px'
  }, [value, view.scale])

  const commit = () => {
    if (done.current) return
    done.current = true
    const s = store.getState()
    const cur = s.objects[object.id]
    s.setEditingText(null)
    if (!cur || cur.type !== 'text') return
    let data = { ...cur.data }
    if (isChecklist) {
      const prev = [...(cur.data.items ?? [])]
      const items: ChecklistItem[] = value
        .split('\n')
        .map((l) => l.trimEnd())
        .filter((l) => l.trim())
        .map((text) => {
          const i = prev.findIndex((p) => p.text === text)
          if (i >= 0) return prev.splice(i, 1)[0]
          return { id: newId(), text, done: false }
        })
      data = { ...data, items }
      if (!items.length) {
        s.commit([{ id: cur.id, delete: true }])
        return
      }
    } else {
      data = { ...data, text: value, ...(value !== data.text ? { spans: undefined } : {}) }
      if (!value.trim()) {
        s.commit([{ id: cur.id, delete: true }])
        return
      }
    }
    s.commit([{ ...cur, data, height: measureTextHeight(data, cur.width) }])
  }

  const d = object.data
  const pad = TEXT_PAD[d.variant]
  const left = (surface.x + object.x) * view.scale + view.x
  const top = (surface.y + object.y) * view.scale + view.y
  const width = object.width * view.scale
  const fs = d.fontSize * view.scale

  return (
    <textarea
      ref={ref}
      value={value}
      data-testid="text-editor"
      onChange={(e) => setValue(e.target.value)}
      onBlur={commit}
      onKeyDown={(e) => {
        e.stopPropagation()
        if (e.key === 'Escape' || (e.key === 'Enter' && (e.metaKey || e.ctrlKey))) {
          e.preventDefault()
          commit()
        }
      }}
      onPointerDown={(e) => e.stopPropagation()}
      placeholder={isChecklist ? 'One item per line' : 'Type here'}
      spellCheck
      className="absolute z-20 resize-none overflow-hidden border-0 bg-transparent outline-none"
      style={{
        left,
        top,
        width,
        minHeight: fs * LINE_HEIGHT + pad * 2 * view.scale,
        padding: isChecklist ? `${pad * view.scale}px ${pad * view.scale}px ${pad * view.scale}px ${(pad + d.fontSize * 0.95 + 10) * view.scale}px` : pad * view.scale,
        fontSize: fs,
        lineHeight: isChecklist ? `${d.fontSize * 1.7 * view.scale}px` : LINE_HEIGHT,
        fontFamily: fontStack(d.font),
        fontStyle: d.italic ? 'italic' : 'normal',
        fontWeight: d.bold || d.variant === 'heading' ? 700 : 400,
        color: d.color,
        textAlign: d.align,
        transform: object.rotation ? `rotate(${object.rotation}deg)` : undefined,
        transformOrigin: 'top left',
        caretColor: '#0a84ff',
        boxShadow: '0 0 0 1.5px rgba(10,132,255,0.6)',
        borderRadius: 8,
      }}
    />
  )
}
