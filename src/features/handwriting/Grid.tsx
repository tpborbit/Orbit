/* Settings › My handwriting's grid (iPad: ShellHandwriting.swift and ShellHandwritingLearn.swift): every letter written
 * once in a box (up to three versions), saved as you go; "Learn from my words" learns the spacing from a few lines.
 * Only the pen (S Pen) or a mouse writes unless "Finger draws too" is on. */
import { useEffect, useMemo, useRef, useState } from 'react'
import { createPortal } from 'react-dom'
import { useLiveQuery } from 'dexie-react-hooks'
import { Ellipsis, GraduationCap, Pencil, Trash2, Type, X } from 'lucide-react'
import { db } from '../../db/db'
import { PaperButton, PaperSegmented, PaperSheet, askText, openMenu, useBackClose } from '../../app/paper'
import { confirmDialog } from '../../components/glass'
import { toast } from '../../components/glass/toast'
import { useSettings } from '../../stores/settings'
import { fitGlyph, handwrite, isMark } from './engine'
import { learn, withLearned, type WrittenLine } from './learn'
import { defaultHandwritingId, deleteHandwriting, saveHandwriting, setDefaultHandwriting } from './store'
import { ENGLISH_KEYS, NUMBER_KEYS, THAI_EXTRA, THAI_KEYS } from './testHand'
import type { Glyph, Handwriting } from './types'
import './handwriting.css'

const TABS = [
  { id: 'en', name: 'English', keys: ENGLISH_KEYS },
  { id: 'th', name: 'ไทย', keys: [...THAI_KEYS, ...THAI_EXTRA] },
  { id: 'num', name: 'Numbers & symbols', keys: NUMBER_KEYS },
] as const
const TOTAL = TABS.reduce((n, t) => n + t.keys.length, 0)
const spoken = (k: string) => (k.endsWith('.nofoot') ? `${k[0]} without its foot` : isMark(k) ? `◌${k}` : k)
const shown = (k: string) => (k.endsWith('.nofoot') ? k[0] : isMark(k) ? `◌${k}` : k)

type Box = 'XS' | 'S' | 'M' | 'L'
const HEIGHT: Record<Box, number> = { XS: 140, S: 150, M: 220, L: 300 }
/** XS: about the size of handwriting in a notebook */
const SMALL_EM = 28

/** the box's geometry (docs/handwriting.md): em = height / 1.3, baseline at 72 % */
const emOf = (box: Box) => (box === 'XS' ? SMALL_EM : HEIGHT[box] / 1.3)

const path = (s: number[]) => {
  let d = ''
  for (let i = 0; i + 2 < s.length; i += 3) d += `${d ? 'L' : 'M'}${s[i]} ${s[i + 1]}`
  return s.length === 3 ? `${d}l0.001 0` : d
}

/** a written letter, small */
function GlyphPicture({ glyph, k }: { glyph: Glyph; k: string }) {
  const g = fitGlyph(k, glyph)
  return (
    <svg viewBox={`${isMark(k) ? -0.6 : -0.15} -1 1.1 1.35`} aria-hidden>
      {g.strokes.map((s, i) => (
        <path key={i} d={path(s)} />
      ))}
    </svg>
  )
}

/** a writing box; strokes come back in em units, baseline y = 0, x in em from the box's left */
function Pad({ box, finger, height, thai, ghost, old, resetKey, onStroke, onStart }: {
  box: Box
  finger: boolean
  height?: number
  thai?: boolean
  ghost?: string
  old?: Glyph
  resetKey: string
  onStroke: (all: number[][]) => void
  onStart?: () => void
}) {
  const h = height ?? HEIGHT[box]
  const em = height ? height / 1.3 : emOf(box)
  const base = h * 0.72
  const svg = useRef<SVGSVGElement>(null)
  const [strokes, setStrokes] = useState<number[][]>([])
  const cur = useRef<number[] | null>(null)
  const [width, setWidth] = useState(320)
  useEffect(() => {
    setStrokes([])
    cur.current = null
  }, [resetKey])
  useEffect(() => {
    const el = svg.current
    if (!el) return
    const ro = new ResizeObserver(() => setWidth(el.clientWidth))
    ro.observe(el)
    return () => ro.disconnect()
  }, [])
  const point = (e: PointerEvent | React.PointerEvent) => {
    const r = svg.current!.getBoundingClientRect()
    const p = e.pointerType === 'pen' && e.pressure ? e.pressure : 0.5
    return [+((e.clientX - r.left) / em).toFixed(4), +((e.clientY - r.top - base) / em).toFixed(4), +p.toFixed(3)]
  }
  const [, redraw] = useState(0)
  const end = () => {
    if (!cur.current) return
    const next = [...strokes, cur.current]
    cur.current = null
    setStrokes(next)
    onStroke(next)
  }
  const lines = thai
    ? ([['tone', -0.93, -0.78, '#e5484d'], ['vowel above', -0.78, -0.6, '#f08c00'], ['consonant', -0.6, 0, '#1c7ed6'], ['vowel below', 0, 0.28, '#2f9e44']] as const)
    : null
  // the version already there, in its place from the left guide
  const left = width * 0.18
  const oldX = old && (old.advance === 0 ? width / 2 : left)
  return (
    <svg
      ref={svg}
      className="hw-pad"
      data-testid="hw-pad"
      height={h}
      onPointerDown={(e) => {
        if (e.pointerType === 'touch' && !finger) return
        e.currentTarget.setPointerCapture(e.pointerId)
        onStart?.()
        cur.current = point(e)
        redraw((n) => n + 1)
      }}
      onPointerMove={(e) => {
        if (!cur.current) return
        const all = e.nativeEvent.getCoalescedEvents?.() ?? []
        for (const c of all.length ? all : [e.nativeEvent]) cur.current.push(...point(c))
        redraw((n) => n + 1)
      }}
      onPointerUp={end}
      onPointerCancel={end}
    >
      {lines ? (
        lines.map(([name, a, b, c]) => (
          <g key={name}>
            <rect x={10} y={base + a * em + 1.5} width={Math.max(0, width - 20)} height={(b - a) * em - 3} fill="none" stroke={c} strokeOpacity={0.35} strokeDasharray="5 4" />
            {box !== 'XS' && (
              <text x={16} y={base + a * em + 12}>
                {name}
              </text>
            )}
          </g>
        ))
      ) : (
        <>
          {[-0.72, -0.48, 0.28].map((y) => (
            <line key={y} x1={14} x2={width - 14} y1={base + y * em} y2={base + y * em} className="hw-guide" />
          ))}
          {box !== 'XS' && (
            <>
              <text x={18} y={base - 0.72 * em - 4}>tall letters</text>
              <text x={18} y={base - 4}>baseline</text>
              <text x={18} y={base + 0.28 * em - 4}>tails (g, p, y)</text>
            </>
          )}
        </>
      )}
      <line x1={14} x2={width - 14} y1={base} y2={base} className="hw-base" />
      {!strokes.length && !cur.current && !old && ghost && (
        <text x={width / 2} y={base} textAnchor="middle" className="hw-ghost" style={{ fontSize: em }}>
          {ghost}
        </text>
      )}
      {!strokes.length && old && (
        <g className="hw-old" transform={`translate(${oldX} ${base}) scale(${em})`}>
          {old.strokes.map((s, i) => (
            <path key={i} d={path(s)} />
          ))}
        </g>
      )}
      <g className="hw-ink" transform={`translate(0 ${base}) scale(${em})`}>
        {[...strokes, ...(cur.current ? [cur.current] : [])].map((s, i) => (
          <path key={i} d={path(s)} />
        ))}
      </g>
    </svg>
  )
}

/** written strokes as a kept glyph: from the letter's own left edge; marks end at x = 0 */
export function glyphFrom(key: string, strokes: number[][]): Glyph {
  const xs = strokes.flatMap((s) => s.filter((_, i) => i % 3 === 0))
  const min = Math.min(...xs)
  const max = Math.max(...xs)
  const mark = isMark(key)
  const ox = mark ? max : min - 0.04
  const r = (v: number) => Math.round(v * 1000) / 1000
  return { strokes: strokes.map((s) => s.map((v, i) => (i % 3 === 0 ? r(v - ox) : r(v)))), advance: mark ? 0 : r(max - min + 0.16) }
}

export function HandwritingGrid({ id, onClose, learn }: { id: string | null; onClose: () => void; learn?: boolean }) {
  const settings = useSettings()
  const stored = useLiveQuery(async () => (id ? ((await db.handwritings.get(id)) ?? null) : null), [id])
  const count = useLiveQuery(() => db.handwritings.count(), [])
  const [hw, setHw] = useState<(Partial<Handwriting> & { glyphs: Record<string, Glyph[]> }) | null>(null)
  useEffect(() => {
    if (hw || count === undefined || (id && stored === undefined)) return
    setHw(stored ?? { glyphs: {}, name: count ? `Handwriting ${count + 1}` : 'My handwriting' })
  }, [stored, count, id, hw])
  const [tab, setTab] = useState<(typeof TABS)[number]['id']>('en')
  const [index, setIndex] = useState(0)
  const [version, setVersion] = useState(0)
  const [box, setBoxState] = useState<Box>(() => (localStorage.getItem('orbit-hw-box-size') as Box) || 'L')
  const [finger, setFinger] = useState(() => (localStorage.getItem('orbit-hw-finger') ?? String(settings.inputMode === 'finger-draw')) === 'true')
  const [drawn, setDrawn] = useState<number[][]>([])
  const [clearNo, setClearNo] = useState(0)
  const [learning, setLearning] = useState(!!learn)
  /** you tapped a tile to redo one letter: stay on it */
  const picked = useRef(false)
  const timer = useRef(0)
  const keys = TABS.find((t) => t.id === tab)!.keys as readonly string[]
  const key = keys[Math.min(index, keys.length - 1)]
  const versions = hw?.glyphs[key] ?? []
  const v = Math.min(version, Math.min(2, versions.length))

  const store = async (next: NonNullable<typeof hw>) => {
    setHw(next)
    const saved = await saveHandwriting(next)
    setHw((h) => (h ? { ...h, id: saved } : h))
    next.id = saved
  }
  const wipe = () => {
    window.clearTimeout(timer.current)
    setDrawn([])
    setClearNo((n) => n + 1)
  }
  /** keep what's written for this letter; only the version in the box changes */
  const commit = (strokes = drawn) => {
    window.clearTimeout(timer.current)
    if (!hw || !strokes.length) return false
    const list = [...versions]
    if (v < list.length) list[v] = glyphFrom(key, strokes)
    else list.push(glyphFrom(key, strokes))
    void store({ ...hw, glyphs: { ...hw.glyphs, [key]: list.slice(0, 3) } })
    wipe()
    return true
  }
  const goTo = (i: number, byHand = false) => {
    commit()
    wipe()
    picked.current = byHand
    setIndex(i)
    setVersion(0)
  }
  const next = () => {
    const had = commit()
    if (index + 1 >= keys.length) return void (had || onClose())
    picked.current = false
    wipe()
    setIndex(index + 1)
    setVersion(0)
  }
  const close = () => {
    commit()
    onClose()
  }
  useBackClose(true, close)
  // a short pause after the last stroke: the letter is done (letters of several strokes have time between them)
  const latest = useRef({ commit, next })
  latest.current = { commit, next }
  const onStroke = (all: number[][]) => {
    setDrawn(all)
    window.clearTimeout(timer.current)
    timer.current = window.setTimeout(() => (picked.current ? latest.current.commit(all) : latest.current.next()), 1600)
  }
  // (the timer's closure sees the strokes through this)
  useEffect(() => () => window.clearTimeout(timer.current), [])

  const clear = () => {
    if (drawn.length) return wipe()
    if (!hw || v >= versions.length) return
    const list = versions.filter((_, i) => i !== v)
    const glyphs = { ...hw.glyphs, [key]: list }
    if (!list.length) delete glyphs[key]
    setVersion(Math.max(0, list.length - 1))
    void store({ ...hw, glyphs })
  }

  const done = useMemo(() => TABS.flatMap((t) => t.keys as readonly string[]).filter((k) => hw?.glyphs[k]?.length).length, [hw])
  if (!hw) return null
  const has = v < versions.length

  return createPortal(
    <div className="hw" role="dialog" aria-modal="true" aria-label="My handwriting" data-testid="hw-grid">
      <header>
        <button
          type="button"
          className="hw-name"
          onClick={() => askText({ title: 'Name', value: hw.name, done: (name) => void store({ ...hw, name }) })}
        >
          <b>{hw.name}</b> <Pencil size={14} />
          <small>
            · {done} of {TOTAL}
          </small>
        </button>
        <button
          type="button"
          className="hw-icon"
          aria-label="More"
          onClick={(e) =>
            openMenu(e.currentTarget, [
              !!hw.id && { label: 'Learn from my words', icon: <GraduationCap size={17} />, onClick: () => (commit(), setLearning(true)) },
              !!hw.id && { label: 'Use in the Text tool', icon: <Type size={17} />, checked: defaultHandwritingId() === hw.id, onClick: () => (setDefaultHandwriting(hw.id!), toast('The Text tool will use it', 'success')) },
              !!hw.id && {
                label: 'Delete handwriting',
                icon: <Trash2 size={17} />,
                danger: true,
                onClick: async () => {
                  if (!(await confirmDialog({ title: `Delete “${hw.name}”?`, body: 'Ink already on your pages stays. This handwriting goes to the Recycle Bin on every device.', confirmLabel: 'Delete', danger: true }))) return
                  await deleteHandwriting(hw.id!)
                  onClose()
                },
              },
            ])
          }
        >
          <Ellipsis size={20} />
        </button>
        <button type="button" className="hw-icon" aria-label="Done" onClick={close}>
          <X size={22} />
        </button>
      </header>
      <div className="hw-body">
        <div className="hw-list">
          <PaperSegmented
            label="Which letters"
            value={tab}
            onChange={(t) => {
              commit()
              wipe()
              setTab(t)
              setIndex(0)
              setVersion(0)
            }}
            options={TABS.map((t) => ({ value: t.id, label: t.name }))}
          />
          <div className="hw-tiles" data-testid="hw-tiles">
            {keys.map((k, i) => (
              <button key={k} type="button" aria-pressed={i === index} aria-label={spoken(k)} onClick={() => goTo(i, true)}>
                <small>{shown(k)}</small>
                {hw.glyphs[k]?.[0] && <GlyphPicture glyph={hw.glyphs[k][0]} k={k} />}
                {(hw.glyphs[k]?.length ?? 0) > 1 && <em>{hw.glyphs[k].length}</em>}
              </button>
            ))}
          </div>
        </div>
        <div className="hw-write">
          <div className="hw-caption">
            “{spoken(key)}” · {has ? `VERSION ${v + 1}` : versions.length ? 'NEW VERSION' : 'NOT WRITTEN YET'}
          </div>
          <div className="hw-pickers">
            <PaperSegmented
              label="Version of this letter"
              value={String(v)}
              onChange={(n) => {
                if (Number(n) > versions.length) return
                commit()
                wipe()
                setVersion(Number(n))
              }}
              options={[0, 1, 2].map((i) => ({ value: String(i), label: i === versions.length && i > 0 ? '+' : String(i + 1) }))}
            />
            <PaperSegmented
              label="Writing box size"
              value={box}
              onChange={(b) => {
                localStorage.setItem('orbit-hw-box-size', b)
                wipe()
                setBoxState(b)
              }}
              options={(['XS', 'S', 'M', 'L'] as const).map((b) => ({ value: b, label: b }))}
            />
          </div>
          <Pad
            box={box}
            finger={finger}
            thai={tab === 'th'}
            ghost={key.endsWith('.nofoot') ? key[0] : key}
            old={has ? versions[v] : undefined}
            resetKey={`${tab}|${key}|${v}|${clearNo}`}
            onStroke={onStroke}
            onStart={() => window.clearTimeout(timer.current)}
          />
          <label className="hw-finger">
            <input
              type="checkbox"
              checked={finger}
              onChange={(e) => {
                localStorage.setItem('orbit-hw-finger', String(e.target.checked))
                setFinger(e.target.checked)
              }}
            />
            Finger draws too
          </label>
          <div className="hw-buttons">
            <PaperButton onClick={clear}>{has && !drawn.length && versions.length > 1 ? `Remove ${v + 1}` : 'Clear'}</PaperButton>
            <PaperButton
              disabled={!(versions.length || drawn.length) || versions.length >= 3}
              onClick={() => {
                const had = commit()
                setVersion(Math.min(2, versions.length + (had && v >= versions.length ? 1 : 0)))
                picked.current = true
              }}
            >
              Write another “{spoken(key)}”
            </PaperButton>
            <PaperButton variant="primary" onClick={next}>
              {index + 1 < keys.length ? `Next: ${spoken(keys[index + 1])} →` : `Done with ${TABS.find((t) => t.id === tab)!.name}`}
            </PaperButton>
          </div>
        </div>
      </div>
      {learning && hw.id && <Learn id={hw.id} finger={finger} onClose={() => (setLearning(false), void db.handwritings.get(hw.id!).then((h) => h && setHw(h)))} />}
    </div>,
    document.body,
  )
}

const LINES = ['the quick brown fox', 'jumps over a lazy dog', 'mast cells and blood', 'กินยา หลังอาหาร', 'ปวดหัว มีไข้ต่ำ', 'น้ำตาล ในเลือด']
const SAMPLE = 'Mast cells ยาแก้แพ้'

/** "Learn my spacing": a few lines you write, whose words are known */
function Learn({ id, finger, onClose }: { id: string; finger: boolean; onClose: () => void }) {
  const hw = useLiveQuery(() => db.handwritings.get(id), [id])
  const [at, setAt] = useState(0)
  const [written, setWritten] = useState<Record<number, number[][]>>({})
  const [keep, setKeep] = useState(true)
  const [clearNo, setClearNo] = useState(0)
  const order = Object.keys(written).map(Number).sort()
  const lines: WrittenLine[] = order.map((i) => ({ text: LINES[i], strokes: written[i] }))
  const l = hw ? learn(lines, hw) : null
  const after = hw && l ? withLearned(hw, l, keep) : null
  const found = l?.lines[order.indexOf(at)]
  const picture = (x: Handwriting) => {
    const out = handwrite(SAMPLE, x, { size: 26, color: 'currentColor', width: 2000, lineHeight: 40, messiness: 0.2, seed: 5 })
    return (
      <svg viewBox={`-4 -8 ${Math.max(200, out.width + 8)} 48`}>
        {out.strokes.map((s, i) => (
          <path key={i} d={path(s.points)} strokeWidth={s.size} />
        ))}
      </svg>
    )
  }
  const finish = async (all: Record<number, number[][]>) => {
    const h = await db.handwritings.get(id)
    const idx = Object.keys(all).map(Number).sort()
    if (h && idx.length) {
      const got = learn(idx.map((i) => ({ text: LINES[i], strokes: all[i] })), h)
      await saveHandwriting(withLearned(h, got, keep))
      toast(got.letterGap !== undefined ? 'Your spacing is learned' : 'Saved. Not enough separate letters to learn the spacing yet', 'success')
    }
    onClose()
  }
  const go = (all: Record<number, number[][]>) => {
    if (at + 1 >= LINES.length) return void finish(all)
    setAt(at + 1)
  }
  const last = at === LINES.length - 1
  return (
    <PaperSheet open onClose={onClose} title={`Learn my spacing · ${at + 1} of ${LINES.length}`} width={720} testid="hw-learn-sheet">
      <div className="hw-caption">WRITE THIS LINE</div>
      <div className="hw-line">{LINES[at]}</div>
      <Pad box="S" height={130} finger={finger} resetKey={`${at}|${clearNo}`} onStroke={(all) => setWritten((w) => ({ ...w, [at]: all }))} />
      <p className="pp-hint">
        {!written[at]
          ? 'Write it the way you normally do. Separate letters work best.'
          : !found
            ? 'Looking…'
            : found.found === found.of
              ? `✓ ${found.found} letters found`
              : found.found === 0
                ? 'Letters are joined, so this line is left out'
                : `${found.found} of ${found.of} letters found; joined words are left out`}
      </p>
      {hw && after && (
        <div className="hw-preview">
          <div className="hw-caption">BEFORE → AFTER</div>
          {picture(hw)}
          {picture(after)}
        </div>
      )}
      <label className="hw-finger">
        <input type="checkbox" checked={keep} onChange={(e) => setKeep(e.target.checked)} />
        Keep these letters as extra versions
      </label>
      <div className="hw-buttons">
        <PaperButton
          onClick={() => {
            const { [at]: _drop, ...rest } = written
            setWritten(rest)
            go(rest)
          }}
        >
          Skip
        </PaperButton>
        <PaperButton
          onClick={() => {
            const { [at]: _drop, ...rest } = written
            setWritten(rest)
            setClearNo((n) => n + 1)
          }}
        >
          Clear
        </PaperButton>
        <PaperButton variant="primary" onClick={() => go(written)}>
          {last ? 'Done' : 'Next line →'}
        </PaperButton>
      </div>
    </PaperSheet>
  )
}
