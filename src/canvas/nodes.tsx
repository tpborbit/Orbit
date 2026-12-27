import { memo, useEffect, useMemo, useRef, useState } from 'react'
import { bezierThrough, isCurve } from './underline'
import { cornellLines } from './cornell'
import { Arrow, Circle, Ellipse, Group, Image as KImage, Line, Rect, Shape, Text } from 'react-konva'
import type Konva from 'konva'
import { useLiveQuery } from 'dexie-react-hooks'
import { addDays, endOfMonth, format, getDay, startOfMonth } from 'date-fns'
import { db } from '../db/db'
import type { CanvasObject, TextData } from '../db/types'
import { strokePath, INK_PRESETS } from './ink'
import { drawPencil } from './pencil'
import { CHECK_ROW, FONT_FAMILY, LINE_HEIGHT, TEXT_PAD, fontStack, fontStyle, layoutRich, loadTextFonts } from './text'
import { invertColor, tapGate, useCanvasData, useInvert, useViewScale } from './context'
import { useDisplayImage, usePdfPageBitmap } from './media'
import { animateGif, loadGif, type GifPlayer } from './gif'
import { formatClock, toDateKey } from '../lib/util'
import { goalProgress, projectProgress } from '../lib/metrics'
import { useFocus, MODE_LABEL } from '../stores/focus'
import { remaining } from '../lib/timer'
import { objectBounds } from './geometry'
import { WashiNode } from './washi'

type Obj<T extends CanvasObject['type']> = Extract<CanvasObject, { type: T }>

/** the app's main colour (Settings → style / accent): cards on the page follow it */
function themeAccent(): string {
  if (typeof document === 'undefined') return '#0a84ff'
  const v = getComputedStyle(document.documentElement).getPropertyValue('--accent').trim()
  return v || '#0a84ff'
}

const PRIORITY_COLOR = { high: '#ff3b30', medium: '#ff9500', low: '#0a84ff', none: 'transparent' } as const

/** Stop a tap on an interactive control from selecting / dragging the object. */
const stop = (e: Konva.KonvaEventObject<Event>) => {
  e.cancelBubble = true
}

/* ------------------------------- Strokes ------------------------------ */

const path2dCache = new Map<string, Path2D>()
function path2d(d: string) {
  let p = path2dCache.get(d)
  if (!p) {
    p = new Path2D(d)
    if (path2dCache.size > 6000) path2dCache.clear()
    path2dCache.set(d, p)
  }
  return p
}

/** Ink is drawn with a native Path2D (fast); the hit area is a wider stroke so thin lines are easy to tap. */
export const StrokeNode = memo(function StrokeNode({ o }: { o: Obj<'stroke'> }) {
  const d = strokePath(o.data)
  const inv = useInvert()
  // highlighter stays as is: it is translucent and must remain visible on either background
  const color = inv && o.data.tool !== 'highlighter' ? invertColor(o.data.color) : o.data.color
  const hitW = Math.max(12, o.data.size * 2)
  return (
    <Shape
      width={o.width}
      height={o.height}
      opacity={o.data.opacity ?? INK_PRESETS[o.data.tool].opacity}
      perfectDrawEnabled={false}
      sceneFunc={(ctx) => {
        const c = ctx._context
        if (o.data.tool === 'pencil') return drawPencil(c, path2d(d), o.data.points, o.data.size, o.data.pressure, color)
        c.fillStyle = color
        c.fill(path2d(d))
      }}
      hitFunc={(ctx, shape) => {
        const c = ctx._context
        const p = path2d(d)
        c.fillStyle = shape.colorKey
        c.strokeStyle = shape.colorKey
        c.lineWidth = hitW
        c.lineJoin = 'round'
        c.lineCap = 'round'
        c.fill(p)
        c.stroke(p)
      }}
    />
  )
})

/* -------------------------------- Text -------------------------------- */

export const TextNode = memo(function TextNode({ o, editing }: { o: Obj<'text'>; editing: boolean }) {
  const d = o.data
  // a bundled font (Sarabun) arrives a moment later: draw again once it has
  const [, fontReady] = useState(0)
  useEffect(() => {
    if (d.font !== 'sarabun') return
    let alive = true
    void loadTextFonts([d.font]).then(() => alive && fontReady((n) => n + 1))
    return () => {
      alive = false
    }
  }, [d.font])
  const pad = TEXT_PAD[d.variant]
  const data = useCanvasData()
  const inv = useInvert()
  // text on its own background (sticky / callout / filled) keeps its colours; plain text follows the page
  const ink = inv && d.variant !== 'sticky' && d.variant !== 'callout' && !d.fill ? invertColor(d.color) : d.color
  const isEmpty = !d.text && !(d.items && d.items.length)
  const placeholder = d.variant === 'checklist' ? 'Checklist' : 'Text'
  return (
    <>
      {d.variant === 'sticky' && (
        <Rect
          width={o.width}
          height={o.height}
          fill={d.fill || '#ffe680'}
          cornerRadius={6}
          shadowColor="black"
          shadowOpacity={0.12}
          shadowBlur={10}
          shadowOffsetY={3}
          perfectDrawEnabled={false}
        />
      )}
      {d.variant === 'callout' && (
        <>
          <Rect width={o.width} height={o.height} fill={d.fill || '#e6f0ff'} cornerRadius={12} />
          <Rect width={4} height={o.height - 16} y={8} x={0} fill={themeAccent()} cornerRadius={2} />
        </>
      )}
      {d.variant !== 'sticky' && d.variant !== 'callout' && (
        <Rect width={o.width} height={o.height} fill={d.fill || 'rgba(0,0,0,0)'} cornerRadius={8} />
      )}
      {!editing && d.variant !== 'checklist' && !!d.spans?.length && !isEmpty && (
        <Shape
          x={pad}
          y={pad}
          listening={false}
          perfectDrawEnabled={false}
          sceneFunc={(kctx) => {
            const ctx = kctx._context
            const follow = inv && d.variant !== 'sticky' && d.variant !== 'callout' && !d.fill
            const { pieces } = layoutRich(d, Math.max(10, o.width - pad * 2), ink)
            ctx.textBaseline = 'middle'
            for (const p of pieces) {
              ctx.font = p.font
              ctx.fillStyle = follow && p.color !== ink ? invertColor(p.color) : p.color
              ctx.fillText(p.text, p.x, p.y)
              if (p.underline) ctx.fillRect(p.x, p.y + p.size * 0.42, p.width, Math.max(1, p.size / 14))
            }
          }}
        />
      )}
      {!editing && d.variant !== 'checklist' && !d.spans?.length && (
        <Text
          x={pad}
          y={pad}
          width={Math.max(10, o.width - pad * 2)}
          text={isEmpty ? placeholder : d.text}
          opacity={isEmpty ? 0.35 : 1}
          fontSize={d.fontSize}
          fontFamily={fontStack(d.font)}
          fontStyle={fontStyle(d)}
          textDecoration={d.underline ? 'underline' : ''}
          fill={ink}
          align={d.align}
          lineHeight={LINE_HEIGHT}
          wrap="word"
          perfectDrawEnabled={false}
        />
      )}
      {!editing &&
        d.variant === 'checklist' &&
        (isEmpty ? (
          <Text x={pad} y={pad} text="Checklist" opacity={0.35} fontSize={d.fontSize} fontFamily={fontStack(d.font)} fill={ink} />
        ) : (
          (d.items ?? []).map((it, i) => {
            const rowH = d.fontSize * CHECK_ROW
            const y = pad + i * rowH
            const box = d.fontSize * 0.95
            return (
              <Group key={it.id} y={y}>
                <Rect
                  x={pad}
                  y={(rowH - box) / 2}
                  width={box}
                  height={box}
                  cornerRadius={box * 0.28}
                  stroke={it.done ? '#34c759' : ink}
                  opacity={it.done ? 1 : 0.6}
                  strokeWidth={1.6}
                  fill={it.done ? '#34c759' : 'rgba(0,0,0,0)'}
                  hitStrokeWidth={10}
                  onClick={(e) => {
                    if (!data.interactive && !tapGate.forced) return
                    stop(e)
                    data.actions.toggleChecklistItem(o.id, it.id)
                  }}
                  onTap={(e) => {
                    if (!data.interactive && !tapGate.forced) return
                    stop(e)
                    data.actions.toggleChecklistItem(o.id, it.id)
                  }}
                />
                {it.done && (
                  <Line
                    points={[pad + box * 0.22, rowH / 2, pad + box * 0.42, rowH / 2 + box * 0.2, pad + box * 0.78, rowH / 2 - box * 0.22]}
                    stroke="#fff"
                    strokeWidth={2}
                    lineCap="round"
                    lineJoin="round"
                    listening={false}
                  />
                )}
                <Text
                  x={pad + box + 10}
                  y={(rowH - d.fontSize * LINE_HEIGHT) / 2 + 2}
                  width={Math.max(10, o.width - pad * 2 - box - 10)}
                  text={it.text}
                  fontSize={d.fontSize}
                  fontFamily={fontStack(d.font)}
                  fill={ink}
                  opacity={it.done ? 0.5 : 1}
                  textDecoration={it.done ? 'line-through' : ''}
                  wrap="none"
                  ellipsis
                  lineHeight={LINE_HEIGHT}
                />
              </Group>
            )
          })
        ))}
    </>
  )
})

/* ------------------------------- Shapes ------------------------------- */

export const ShapeNode = memo(function ShapeNode({ o }: { o: Obj<'shape'> }) {
  const d = o.data
  // translucent shapes (highlights) keep their colour; solid shapes follow the inverted page
  const inv = useInvert() && (d.opacity ?? 1) > 0.6
  const stroke = d.stroke && inv ? invertColor(d.stroke) : d.stroke
  const common = {
    stroke: stroke || undefined,
    strokeWidth: d.strokeWidth,
    fill: (d.fill && inv ? invertColor(d.fill) : d.fill) || undefined,
    perfectDrawEnabled: false,
    hitStrokeWidth: Math.max(14, d.strokeWidth * 3),
    opacity: d.opacity ?? 1,
    dash: d.dotted ? [0.001, d.strokeWidth * 2 * (d.dashScale ?? 1)] : d.dash ? [d.strokeWidth * 3 * (d.dashScale ?? 1), d.strokeWidth * 2.2 * (d.dashScale ?? 1)] : undefined,
    ...(d.dotted ? { lineCap: 'round' as const } : {}),
  }
  switch (d.kind) {
    case 'rect':
      return <Rect width={o.width} height={o.height} cornerRadius={Math.min(d.radius ?? 6, o.width / 2, o.height / 2)} {...common} fillEnabled={!!d.fill} />
    case 'tape': {
      // study tape: solid while it covers; tapped open it's a faint outline of where it was
      const c = d.fill || d.stroke || '#ff9f0a'
      return d.revealed ? (
        <Rect width={o.width} height={o.height} cornerRadius={4} fill={c} opacity={0.14} stroke={c} strokeWidth={1.2} dash={[5, 4]} perfectDrawEnabled={false} />
      ) : (
        <Rect width={o.width} height={o.height} cornerRadius={4} fill={c} perfectDrawEnabled={false} shadowColor="black" shadowOpacity={0.12} shadowBlur={3} shadowOffsetY={1} />
      )
    }
    case 'washi':
      return <WashiNode o={o} />
    case 'ellipse':
      return <Ellipse x={o.width / 2} y={o.height / 2} radiusX={o.width / 2} radiusY={o.height / 2} {...common} />
    case 'line': {
      const p = d.points ?? [0, 0, o.width, o.height]
      return isCurve(p, d.curve) ? <Line points={[p[0], p[1], ...bezierThrough(p)]} bezier lineCap="round" {...common} /> : <Line points={p} lineCap="round" {...common} />
    }
    case 'polygon':
      return <Line points={d.points ?? []} closed lineJoin="round" {...common} fillEnabled={!!d.fill} />
    case 'arrow':
      return (
        <Arrow
          points={d.points ?? [0, 0, o.width, o.height]}
          lineCap="round"
          lineJoin="round"
          pointerLength={8 + d.strokeWidth * 2}
          pointerWidth={8 + d.strokeWidth * 2}
          {...common}
          fill={stroke}
        />
      )
  }
})

/* ------------------------------- Images ------------------------------- */

export const ImageNode = memo(function ImageNode({ o }: { o: Obj<'image'> }) {
  const { display, error } = useDisplayImage(o.data.fileId)
  const img = display?.source
  // animated GIFs play on the canvas (first frame until decoded, and in exports)
  const [gif, setGif] = useState<GifPlayer | null>(null)
  const kref = useRef<Konva.Image>(null)
  useEffect(() => {
    let alive = true
    void loadGif(o.data.fileId).then((g) => alive && setGif(g))
    return () => {
      alive = false
    }
  }, [o.data.fileId])
  useEffect(() => {
    if (!gif || !kref.current) return
    return animateGif(kref.current, gif)
  }, [gif, img])
  if (!img)
    return (
      <>
        <Rect width={o.width} height={o.height} fill="rgba(127,127,127,0.12)" cornerRadius={8} />
        <Text width={o.width} height={o.height} align="center" verticalAlign="middle" text={error ? 'Image missing' : 'Loading…'} fill="#8e8e93" fontSize={14} />
      </>
    )
  const c = o.data.crop
  // crop is in original pixels; the display copy may be smaller (GIF frames are full size)
  const k = gif ? gif.width / o.data.naturalWidth || 1 : (display?.scale ?? 1)
  const node = (
    <KImage
      ref={kref}
      image={gif ? gif.canvas : img}
      width={o.width}
      height={o.height}
      crop={c ? { x: c.x * k, y: c.y * k, width: c.width * k, height: c.height * k } : undefined}
      opacity={o.data.opacity ?? 1}
      // no rounded corners: a rounded clip around a photo on every redraw is costly on iPadOS 27
      perfectDrawEnabled={false}
    />
  )
  const clip = o.data.clip
  if (!clip || clip.length < 6) return node
  // freehand crop: clip to the traced shape (natural px → object space)
  const cx = c?.x ?? 0
  const cy = c?.y ?? 0
  const sx = o.width / (c?.width ?? o.data.naturalWidth)
  const sy = o.height / (c?.height ?? o.data.naturalHeight)
  return (
    <Group
      clipFunc={(ctx) => {
        ctx.beginPath()
        for (let i = 0; i < clip.length; i += 2) {
          const x = (clip[i] - cx) * sx
          const y = (clip[i + 1] - cy) * sy
          if (i === 0) ctx.moveTo(x, y)
          else ctx.lineTo(x, y)
        }
        ctx.closePath()
      }}
    >
      {node}
    </Group>
  )
})

/* ------------------------------ Comments ------------------------------ */

export const COMMENT_SIZE = 30

export const CommentNode = memo(function CommentNode({ o }: { o: Obj<'comment'> }) {
  const s = COMMENT_SIZE
  return (
    <Group>
      <Rect width={s} height={s} cornerRadius={[s / 2, s / 2, s / 2, 4]} fill={o.data.color} shadowColor="#000" shadowOpacity={0.25} shadowBlur={6} shadowOffsetY={2} />
      <Rect x={8} y={9} width={14} height={2.2} cornerRadius={1} fill="#fff" listening={false} />
      <Rect x={8} y={14} width={14} height={2.2} cornerRadius={1} fill="#fff" listening={false} />
      <Rect x={8} y={19} width={9} height={2.2} cornerRadius={1} fill="#fff" listening={false} />
    </Group>
  )
})

/** Small link badge drawn on items that have a link. */
function LinkBadge({ o }: { o: CanvasObject }) {
  const x = Math.max(0, o.width - 10)
  return (
    <Group x={x} y={-10} listening={false} name="link-badge">
      <Circle radius={10} fill={themeAccent()} stroke="#fff" strokeWidth={1.5} />
      <Line points={[-4, 2, -1, -1]} stroke="#fff" strokeWidth={2} lineCap="round" />
      <Line points={[1, 1, 4, -2]} stroke="#fff" strokeWidth={2} lineCap="round" />
      <Line points={[-2.5, 2.5, 2.5, -2.5]} stroke="#fff" strokeWidth={1.4} lineCap="round" />
    </Group>
  )
}

/* ------------------------------ Card base ----------------------------- */

function Card({ w, h, accent, children }: { w: number; h: number; accent?: string; children?: React.ReactNode }) {
  const { paper } = useCanvasData()
  return (
    <>
      <Rect
        width={w}
        height={h}
        fill={paper.card}
        stroke={paper.cardBorder}
        strokeWidth={1}
        cornerRadius={16}
        shadowColor="black"
        shadowOpacity={0.08}
        shadowBlur={14}
        shadowOffsetY={4}
        shadowForStrokeEnabled={false}
        perfectDrawEnabled={false}
      />
      {accent && <Rect width={5} height={h - 24} x={0} y={12} fill={accent} cornerRadius={3} listening={false} />}
      {children}
    </>
  )
}

function Missing({ o, label }: { o: CanvasObject; label: string }) {
  const { paper } = useCanvasData()
  return (
    <Card w={o.width} h={o.height}>
      <Text x={16} y={16} width={o.width - 32} text={`${label} was deleted`} fill={paper.cardText2} fontSize={14} fontFamily={FONT_FAMILY} />
    </Card>
  )
}

function Bar({ x, y, w, value, color }: { x: number; y: number; w: number; value: number | null; color: string }) {
  return (
    <>
      <Rect x={x} y={y} width={w} height={6} cornerRadius={3} fill="rgba(127,127,127,0.18)" />
      <Rect x={x} y={y} width={Math.max(0, w * (value ?? 0))} height={6} cornerRadius={3} fill={color} />
    </>
  )
}

/* -------------------------------- Tasks ------------------------------- */

export const TaskCard = memo(function TaskCard({ o }: { o: Obj<'task'> }) {
  const data = useCanvasData()
  const t = data.tasks.get(o.data.refId)
  if (!t) return <Missing o={o} label="This task" />
  const done = t.status === 'done'
  const project = t.projectId ? data.projects.get(t.projectId) : undefined
  const meta = [
    t.dueDate ? `Due ${format(new Date(t.dueDate + 'T00:00'), 'd MMM')}${t.dueTime ? ' ' + t.dueTime : ''}` : null,
    project ? project.name : null,
    t.subtasks.length ? `${t.subtasks.filter((s) => s.done).length}/${t.subtasks.length} subtasks` : null,
  ]
    .filter(Boolean)
    .join('  ·  ')
  const toggle = (e: Konva.KonvaEventObject<Event>) => {
    if (!data.interactive && !tapGate.forced) return
    stop(e)
    data.actions.toggleTask(t.id)
  }
  return (
    <Card w={o.width} h={o.height} accent={t.priority !== 'none' ? PRIORITY_COLOR[t.priority] : undefined}>
      <Circle
        x={28}
        y={30}
        radius={11}
        stroke={done ? '#34c759' : data.paper.cardText2}
        strokeWidth={2}
        fill={done ? '#34c759' : 'rgba(0,0,0,0)'}
        hitStrokeWidth={18}
        onClick={toggle}
        onTap={toggle}
      />
      {done && <Line points={[22, 30, 26.5, 34.5, 34, 25.5]} stroke="#fff" strokeWidth={2.2} lineCap="round" lineJoin="round" listening={false} />}
      <Text
        x={50}
        y={20}
        width={o.width - 66}
        height={Math.max(22, o.height - 52)}
        text={t.title || 'Untitled task'}
        fontSize={17}
        fontStyle="600"
        fontFamily={FONT_FAMILY}
        fill={data.paper.cardText}
        opacity={done ? 0.45 : 1}
        textDecoration={done ? 'line-through' : ''}
        lineHeight={LINE_HEIGHT}
        ellipsis
      />
      <Text x={50} y={o.height - 30} width={o.width - 66} text={meta || 'No due date'} fontSize={13} fontFamily={FONT_FAMILY} fill={data.paper.cardText2} wrap="none" ellipsis />
    </Card>
  )
})

/* ------------------------------ Projects ------------------------------ */

export const ProjectCard = memo(function ProjectCard({ o }: { o: Obj<'project'> }) {
  const data = useCanvasData()
  const p = data.projects.get(o.data.refId)
  if (!p) return <Missing o={o} label="This project" />
  const prog = projectProgress(p.id, data.allTasks)
  return (
    <Card w={o.width} h={o.height} accent={p.color}>
      <Text x={22} y={18} text={`${p.icon}  ${p.name}`} width={o.width - 40} fontSize={18} fontStyle="bold" fontFamily={FONT_FAMILY} fill={data.paper.cardText} wrap="none" ellipsis />
      <Text x={22} y={46} text={p.status.replace('_', ' ').toUpperCase()} fontSize={11} fontStyle="bold" fontFamily={FONT_FAMILY} fill={p.color} letterSpacing={0.6} />
      <Bar x={22} y={o.height - 40} w={o.width - 44} value={prog.ratio} color={p.color} />
      <Text
        x={22}
        y={o.height - 26}
        width={o.width - 44}
        text={prog.total ? `${prog.done} of ${prog.total} tasks done` : 'No tasks yet'}
        fontSize={12}
        fontFamily={FONT_FAMILY}
        fill={data.paper.cardText2}
      />
    </Card>
  )
})

export const GoalCard = memo(function GoalCard({ o }: { o: Obj<'goal'> }) {
  const data = useCanvasData()
  const g = data.goals.get(o.data.refId)
  if (!g) return <Missing o={o} label="This goal" />
  const v = goalProgress(g, data.allTasks)
  const label =
    g.measure.kind === 'numeric'
      ? `${g.measure.current} / ${g.measure.target} ${g.measure.unit}`
      : v === null
        ? 'Link projects with tasks to measure progress'
        : `${Math.round(v * 100)}% across ${g.projectIds.length} project${g.projectIds.length === 1 ? '' : 's'}`
  return (
    <Card w={o.width} h={o.height} accent="#bf5af2">
      <Text x={22} y={16} text="GOAL" fontSize={11} fontStyle="bold" letterSpacing={0.6} fill="#bf5af2" fontFamily={FONT_FAMILY} />
      <Text x={22} y={34} width={o.width - 40} text={g.title} fontSize={18} fontStyle="bold" fontFamily={FONT_FAMILY} fill={data.paper.cardText} wrap="none" ellipsis />
      <Bar x={22} y={o.height - 40} w={o.width - 44} value={v} color="#bf5af2" />
      <Text x={22} y={o.height - 26} width={o.width - 44} text={label} fontSize={12} fontFamily={FONT_FAMILY} fill={data.paper.cardText2} wrap="none" ellipsis />
    </Card>
  )
})

export const NoteCard = memo(function NoteCard({ o }: { o: Obj<'note'> }) {
  const data = useCanvasData()
  const n = data.notes.get(o.data.refId)
  if (!n) return <Missing o={o} label="This note" />
  const body = n.body.replace(/[#*_`>-]/g, '').trim()
  return (
    <Card w={o.width} h={o.height} accent="#ff9500">
      <Text x={22} y={16} text="NOTE" fontSize={11} fontStyle="bold" letterSpacing={0.6} fill="#ff9500" fontFamily={FONT_FAMILY} />
      <Text x={22} y={34} width={o.width - 40} text={n.title || 'Untitled note'} fontSize={17} fontStyle="bold" fontFamily={FONT_FAMILY} fill={data.paper.cardText} wrap="none" ellipsis />
      <Text
        x={22}
        y={60}
        width={o.width - 40}
        height={Math.max(0, o.height - 74)}
        text={body || 'Empty note'}
        fontSize={14}
        lineHeight={1.4}
        fontFamily={FONT_FAMILY}
        fill={data.paper.cardText2}
        ellipsis
      />
    </Card>
  )
})

/* ------------------------------ Documents ----------------------------- */

export const DocumentCard = memo(function DocumentCard({ o }: { o: Obj<'document'> }) {
  const data = useCanvasData()
  const doc = data.documents.get(o.data.refId)
  const scale = useViewScale()
  const first = doc?.pages[0]
  const thumbW = o.width - 28
  const thumbH = Math.max(40, o.height - 76)
  const ratio = first ? Math.min(thumbW / first.width, thumbH / first.height) : 1
  const { bmp } = usePdfPageBitmap(
    doc?.fileId,
    first?.source.kind === 'pdf' ? first.source.index : 0,
    ratio * scale * (window.devicePixelRatio || 1),
    !!doc?.fileId && first?.source.kind === 'pdf',
  )
  if (!doc) return <Missing o={o} label="This document" />
  const pw = first ? first.width * ratio : thumbW
  const ph = first ? first.height * ratio : thumbH
  return (
    <Card w={o.width} h={o.height}>
      <Rect x={(o.width - pw) / 2} y={14} width={pw} height={ph} fill="#fff" stroke="rgba(0,0,0,0.1)" strokeWidth={1} />
      {bmp && <KImage image={bmp.canvas} x={(o.width - pw) / 2} y={14} width={pw} height={ph} listening={false} />}
      <Text x={14} y={o.height - 54} width={o.width - 28} text={doc.title} fontSize={15} fontStyle="bold" fontFamily={FONT_FAMILY} fill={data.paper.cardText} wrap="none" ellipsis />
      <Text
        x={14}
        y={o.height - 32}
        width={o.width - 28}
        text={`${doc.kind === 'pdf' ? 'PDF' : 'Notebook'} · ${doc.pages.length} page${doc.pages.length === 1 ? '' : 's'}`}
        fontSize={12}
        fontFamily={FONT_FAMILY}
        fill={data.paper.cardText2}
      />
    </Card>
  )
})

/**
 * A single PDF/notebook page placed on a board. Keeps its own aspect ratio and shows
 * the page's annotations (read-only, in page coordinates scaled to the object's size).
 */
export const PdfPageNode = memo(function PdfPageNode({ o }: { o: Obj<'pdfPage'> }) {
  const data = useCanvasData()
  const scale = useViewScale()
  const doc = data.documents.get(o.data.documentId)
  const page = doc?.pages.find((p) => p.id === o.data.pageId)
  const k = page ? o.width / page.width : 1
  const { bmp, error } = usePdfPageBitmap(
    doc?.fileId,
    page?.source.kind === 'pdf' ? page.source.index : 0,
    k * scale * (window.devicePixelRatio || 1),
    !!doc?.fileId && page?.source.kind === 'pdf',
  )
  const annots = useLiveQuery(
    () => db.canvasObjects.where('ownerId').equals(`${o.data.documentId}:${o.data.pageId}`).toArray(),
    [o.data.documentId, o.data.pageId],
  )
  if (!doc || !page) return <Missing o={o} label="This page" />
  const sorted = (annots ?? []).slice().sort((a, b) => a.z - b.z)
  return (
    <>
      <Rect
        width={o.width}
        height={o.height}
        fill={doc.paper === 'dark' ? '#1c1d21' : doc.paper === 'cream' ? '#fbf6e9' : '#ffffff'}
        shadowColor="black"
        shadowOpacity={0.14}
        shadowBlur={16}
        shadowOffsetY={4}
        perfectDrawEnabled={false}
      />
      {bmp && <KImage image={bmp.canvas} width={o.width} height={o.height} listening={false} />}
      {page.source.kind === 'template' && <TemplateLines w={page.width} h={page.height} template={page.source.template} k={k} dark={doc.paper === 'dark'} />}
      {error && <Text width={o.width} y={o.height / 2 - 8} align="center" text="Page could not be rendered" fill="#ff3b30" fontSize={14} />}
      <Group scaleX={k} scaleY={k} listening={false} clipX={0} clipY={0} clipWidth={page.width} clipHeight={page.height}>
        {sorted.map((a) => (
          <ObjectNode key={a.id} o={a} draggable={false} listening={false} editing={false} />
        ))}
      </Group>
    </>
  )
})

/** Ruled / dotted / grid lines for notebook template pages (page-local points). */
export function TemplateLines({ w, h, template, k = 1, dark }: { w: number; h: number; template: string; k?: number; dark?: boolean }) {
  const lines = useMemo(() => {
    const out: number[][] = []
    const step = 24
    if (template === 'lined') for (let y = 72; y < h - 24; y += step) out.push([36, y, w - 36, y])
    if (template === 'grid') {
      for (let y = step; y < h; y += step) out.push([0, y, w, y])
      for (let x = step; x < w; x += step) out.push([x, 0, x, h])
    }
    if (template === 'cornell') out.push(...cornellLines(w, h).rules)
    return out
  }, [w, h, template])
  const frame = useMemo(() => (template === 'cornell' ? cornellLines(w, h).frame : []), [w, h, template])
  const color = dark ? 'rgba(255,255,255,0.12)' : 'rgba(30,60,120,0.16)'
  if (template === 'dotted') {
    return (
      <Group scaleX={k} scaleY={k} listening={false}>
        <DotGrid w={w} h={h} color={dark ? 'rgba(255,255,255,0.25)' : 'rgba(30,40,80,0.28)'} />
      </Group>
    )
  }
  return (
    <Group scaleX={k} scaleY={k} listening={false}>
      {/* every rule in ONE path and ONE stroke (see DotGrid) */}
      <Rect
        width={w}
        height={h}
        listening={false}
        perfectDrawEnabled={false}
        sceneFunc={(ctx) => {
          ctx.beginPath()
          for (const [x1, y1, x2, y2] of lines) {
            ctx.moveTo(x1, y1)
            ctx.lineTo(x2, y2)
          }
          ctx.strokeStyle = color
          ctx.lineWidth = 0.75
          ctx.stroke()
          // Cornell: the title line, cue column and summary box, a little stronger
          if (frame.length) {
            ctx.beginPath()
            for (const [x1, y1, x2, y2] of frame) {
              ctx.moveTo(x1, y1)
              ctx.lineTo(x2, y2)
            }
            ctx.strokeStyle = dark ? 'rgba(255,255,255,0.28)' : 'rgba(30,60,120,0.38)'
            ctx.lineWidth = 1.25
            ctx.stroke()
          }
        }}
      />
    </Group>
  )
}

function DotGrid({ w, h, color }: { w: number; h: number; color: string }) {
  return (
    <Rect
      width={w}
      height={h}
      listening={false}
      perfectDrawEnabled={false}
      sceneFunc={(ctx) => {
        // all dots in ONE path and ONE fill: hundreds of separate fills per page made every
        // redraw (selecting/moving an item) stall on iPadOS 27 Safari
        ctx.beginPath()
        for (let x = 24; x < w; x += 24)
          for (let y = 24; y < h; y += 24) {
            ctx.moveTo(x + 0.9, y)
            ctx.arc(x, y, 0.9, 0, Math.PI * 2)
          }
        ctx.fillStyle = color
        ctx.fill()
      }}
    />
  )
}

/* ------------------------------- Widgets ------------------------------ */

export const CalendarWidget = memo(function CalendarWidget({ o }: { o: Obj<'calendar'> }) {
  const data = useCanvasData()
  const today = new Date()
  const start = startOfMonth(today)
  const end = endOfMonth(today)
  const lead = (getDay(start) + 6) % 7 // Monday-first
  const days: Date[] = []
  for (let d = start; d <= end; d = addDays(d, 1)) days.push(d)
  const dueDays = new Set(data.allTasks.filter((t) => t.dueDate && t.status !== 'done' && t.status !== 'cancelled').map((t) => t.dueDate!))
  const pad = 16
  const cw = (o.width - pad * 2) / 7
  const top = 64
  const ch = (o.height - top - pad) / 6
  const todayKey = toDateKey(today)
  return (
    <Card w={o.width} h={o.height}>
      <Text x={pad} y={16} text={format(today, 'MMMM yyyy')} fontSize={18} fontStyle="bold" fontFamily={FONT_FAMILY} fill={data.paper.cardText} />
      {['M', 'T', 'W', 'T', 'F', 'S', 'S'].map((l, i) => (
        <Text key={i} x={pad + i * cw} y={44} width={cw} align="center" text={l} fontSize={11} fontStyle="bold" fontFamily={FONT_FAMILY} fill={data.paper.cardText2} />
      ))}
      {days.map((d, i) => {
        const idx = i + lead
        const col = idx % 7
        const row = Math.floor(idx / 7)
        const key = toDateKey(d)
        const isToday = key === todayKey
        const open = (e: Konva.KonvaEventObject<Event>) => {
          if (!data.interactive && !tapGate.forced) return
          stop(e)
          data.actions.openPlanner(key)
        }
        return (
          <Group key={key} x={pad + col * cw} y={top + row * ch} onClick={open} onTap={open}>
            <Rect width={cw} height={ch} fill="rgba(0,0,0,0)" />
            {isToday && <Circle x={cw / 2} y={ch / 2 - 2} radius={Math.min(cw, ch) / 2 - 3} fill={themeAccent()} />}
            <Text width={cw} y={ch / 2 - 9} align="center" text={String(d.getDate())} fontSize={13} fontFamily={FONT_FAMILY} fill={isToday ? '#fff' : data.paper.cardText} />
            {dueDays.has(key) && <Circle x={cw / 2} y={ch - 5} radius={2.2} fill={isToday ? '#fff' : '#ff9500'} />}
          </Group>
        )
      })}
    </Card>
  )
})

export const FocusWidget = memo(function FocusWidget({ o }: { o: Obj<'focus'> }) {
  const data = useCanvasData()
  const timer = useFocus((s) => s.timer)
  const now = useFocus((s) => s.now)
  const rem = remaining(timer, now)
  const task = timer.taskId ? data.tasks.get(timer.taskId) : undefined
  const focusedMin = Math.round(data.sessionsToday.filter((s) => s.mode === 'focus').reduce((a, s) => a + s.elapsedMs, 0) / 60000)
  const toggle = (e: Konva.KonvaEventObject<Event>) => {
    if (!data.interactive && !tapGate.forced) return
    stop(e)
    data.actions.toggleFocus()
  }
  const running = timer.status === 'running'
  return (
    <Card w={o.width} h={o.height}>
      <Text x={18} y={16} text={MODE_LABEL[timer.mode].toUpperCase()} fontSize={11} fontStyle="bold" letterSpacing={0.6} fill={timer.mode === 'focus' ? themeAccent() : '#34c759'} fontFamily={FONT_FAMILY} />
      <Text x={18} y={34} text={formatClock(rem)} fontSize={40} fontStyle="300" fontFamily={FONT_FAMILY} fill={data.paper.cardText} />
      <Text x={18} y={o.height - 30} width={o.width - 90} text={task ? task.title : `${focusedMin} min focused today`} fontSize={13} fontFamily={FONT_FAMILY} fill={data.paper.cardText2} wrap="none" ellipsis />
      <Group x={o.width - 46} y={o.height / 2} onClick={toggle} onTap={toggle}>
        <Circle radius={24} fill={themeAccent()} />
        {running ? (
          <>
            <Rect x={-7} y={-8} width={5} height={16} fill="#fff" cornerRadius={1} />
            <Rect x={2} y={-8} width={5} height={16} fill="#fff" cornerRadius={1} />
          </>
        ) : (
          <Line points={[-5, -9, 10, 0, -5, 9]} closed fill="#fff" />
        )}
      </Group>
    </Card>
  )
})

export const HabitsWidget = memo(function HabitsWidget({ o }: { o: Obj<'habits'> }) {
  const data = useCanvasData()
  const today = new Date()
  const keys = Array.from({ length: 7 }, (_, i) => toDateKey(addDays(today, i - 6)))
  const done = new Set(data.habitLogs.map((l) => l.id))
  const habits = data.habits.filter((h) => !h.archived).slice(0, 10)
  return (
    <Card w={o.width} h={o.height}>
      <Text x={18} y={16} text="Habits" fontSize={18} fontStyle="bold" fontFamily={FONT_FAMILY} fill={data.paper.cardText} />
      {!habits.length && <Text x={18} y={48} width={o.width - 36} text="Add habits in the Planner to track them here." fontSize={13} fontFamily={FONT_FAMILY} fill={data.paper.cardText2} />}
      {habits.map((h, i) => {
        const y = 50 + i * 32
        const todayDone = done.has(`${h.id}:${keys[6]}`)
        const toggle = (e: Konva.KonvaEventObject<Event>) => {
          if (!data.interactive && !tapGate.forced) return
          stop(e)
          data.actions.toggleHabit(h.id, keys[6])
        }
        return (
          <Group key={h.id} y={y}>
            <Circle x={28} y={12} radius={10} stroke={h.color} strokeWidth={2} fill={todayDone ? h.color : 'rgba(0,0,0,0)'} hitStrokeWidth={16} onClick={toggle} onTap={toggle} />
            <Text x={46} y={4} width={o.width - 46 - 7 * 12 - 20} text={h.name} fontSize={14} fontFamily={FONT_FAMILY} fill={data.paper.cardText} wrap="none" ellipsis />
            {keys.map((k, j) => (
              <Circle key={k} x={o.width - 18 - (6 - j) * 12} y={12} radius={4} fill={done.has(`${h.id}:${k}`) ? h.color : 'rgba(127,127,127,0.22)'} listening={false} />
            ))}
          </Group>
        )
      })}
    </Card>
  )
})

/* ------------------------------ Connector ----------------------------- */

/** Point where the segment from the center of `r` towards `toward` leaves `r`. */
function edgePoint(r: { x: number; y: number; width: number; height: number }, toward: { x: number; y: number }) {
  const cx = r.x + r.width / 2
  const cy = r.y + r.height / 2
  const dx = toward.x - cx
  const dy = toward.y - cy
  if (!dx && !dy) return { x: cx, y: cy }
  const sx = dx ? r.width / 2 / Math.abs(dx) : Infinity
  const sy = dy ? r.height / 2 / Math.abs(dy) : Infinity
  const s = Math.min(sx, sy)
  return { x: cx + dx * s, y: cy + dy * s }
}

export function connectorPoints(o: Obj<'connector'>, objects: Record<string, CanvasObject>) {
  const a = objects[o.data.fromId]
  const b = objects[o.data.toId]
  if (!a || !b) return null
  const ra = objectBounds(a)
  const rb = objectBounds(b)
  const ca = { x: ra.x + ra.width / 2, y: ra.y + ra.height / 2 }
  const cb = { x: rb.x + rb.width / 2, y: rb.y + rb.height / 2 }
  const p1 = edgePoint(ra, cb)
  const p2 = edgePoint(rb, ca)
  return [p1.x, p1.y, p2.x, p2.y]
}

export function ConnectorNode({ o, objects, listening }: { o: Obj<'connector'>; objects: Record<string, CanvasObject>; listening: boolean }) {
  const pts = connectorPoints(o, objects)
  if (!pts) return null
  return (
    <Arrow
      id={o.id}
      name="obj"
      points={pts}
      stroke={o.data.color}
      fill={o.data.color}
      strokeWidth={2}
      pointerLength={o.data.arrow ? 10 : 0}
      pointerWidth={o.data.arrow ? 10 : 0}
      hitStrokeWidth={16}
      listening={listening}
      perfectDrawEnabled={false}
      dash={[]}
    />
  )
}

/* ------------------------------- Wrapper ------------------------------ */

export const DEFAULT_SIZES: Partial<Record<CanvasObject['type'], { width: number; height: number }>> = {
  task: { width: 300, height: 92 },
  project: { width: 300, height: 128 },
  goal: { width: 300, height: 120 },
  note: { width: 280, height: 180 },
  document: { width: 220, height: 300 },
  calendar: { width: 320, height: 300 },
  focus: { width: 280, height: 140 },
  habits: { width: 300, height: 220 },
  comment: { width: 30, height: 30 },
}

/** a card resized bigger or smaller: its words and marks grow or shrink with it (not just the box) */
function scaledCard(o: CanvasObject, draw: (o: CanvasObject) => React.ReactNode): React.ReactNode {
  const d = DEFAULT_SIZES[o.type]
  if (!d) return draw(o)
  const k = Math.max(0.4, Math.min(5, Math.min(o.width / d.width, o.height / d.height)))
  if (Math.abs(k - 1) < 0.02) return draw(o)
  return (
    <Group scaleX={k} scaleY={k}>
      {draw({ ...o, width: o.width / k, height: o.height / k } as CanvasObject)}
    </Group>
  )
}

export const ObjectNode = memo(function ObjectNode({
  o,
  draggable,
  listening,
  editing,
  dim,
}: {
  o: CanvasObject
  draggable: boolean
  listening: boolean
  /** faded: written later in a recording than the current playback position */
  dim?: boolean
  editing: boolean
}) {
  let inner: React.ReactNode = null
  switch (o.type) {
    case 'stroke':
      inner = <StrokeNode o={o} />
      break
    case 'text':
      inner = <TextNode o={o} editing={editing} />
      break
    case 'shape':
      inner = <ShapeNode o={o} />
      break
    case 'image':
      inner = <ImageNode o={o} />
      break
    case 'task':
      inner = scaledCard(o, (x) => <TaskCard o={x as Obj<'task'>} />)
      break
    case 'project':
      inner = scaledCard(o, (x) => <ProjectCard o={x as Obj<'project'>} />)
      break
    case 'goal':
      inner = scaledCard(o, (x) => <GoalCard o={x as Obj<'goal'>} />)
      break
    case 'note':
      inner = scaledCard(o, (x) => <NoteCard o={x as Obj<'note'>} />)
      break
    case 'document':
      inner = <DocumentCard o={o} />
      break
    case 'pdfPage':
      inner = <PdfPageNode o={o} />
      break
    case 'calendar':
      inner = <CalendarWidget o={o} />
      break
    case 'focus':
      inner = <FocusWidget o={o} />
      break
    case 'habits':
      inner = <HabitsWidget o={o} />
      break
    case 'comment':
      inner = <CommentNode o={o} />
      break
    case 'connector':
      return null
  }
  return (
    <Group id={o.id} name="obj" x={o.x} y={o.y} rotation={o.rotation} draggable={draggable && !o.locked} listening={listening} opacity={dim ? 0.15 : 1}>
      {inner}
      {o.link && (o.link.url || o.link.pageId) && <LinkBadge o={o} />}
    </Group>
  )
})

export type { TextData }
