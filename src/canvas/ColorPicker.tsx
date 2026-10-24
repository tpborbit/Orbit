import { Check, Plus } from 'lucide-react'
import { PALETTE, cx } from '../lib/util'

export function ColorSwatches({
  value,
  onChange,
  allowNone,
  colors = PALETTE,
  size = 28,
  nowrap,
  display = (c: string) => c,
}: {
  /** how a colour looks on the page (invert colours mode) */
  display?: (c: string) => string
  value: string
  onChange: (c: string) => void
  allowNone?: boolean
  colors?: string[]
  size?: number
  /** keep on one line (e.g. inside a horizontally scrolling toolbar) */
  nowrap?: boolean
}) {
  const custom = value && !colors.includes(value.toLowerCase()) && !colors.includes(value)
  return (
    <div className={cx('flex items-center gap-1.5', nowrap ? 'shrink-0 flex-nowrap' : 'flex-wrap')} data-testid="color-swatches">
      {allowNone && (
        <button
          type="button"
          aria-label="No colour"
          onClick={() => onChange('')}
          className={cx('relative rounded-full border border-[var(--separator)] bg-white', !value && 'ring-2 ring-[var(--accent)] ring-offset-2 ring-offset-transparent')}
          style={{ width: size, height: size }}
        >
          <span className="absolute inset-0 m-auto h-[2px] w-[70%] rotate-45 rounded bg-[#ff3b30]" />
        </button>
      )}
      {colors.map((c, i) => (
        <button
          key={`${c}-${i}`}
          type="button"
          aria-label={`Colour ${c}`}
          onClick={() => onChange(c)}
          className={cx(
            'flex items-center justify-center rounded-full border border-black/10 transition-transform active:scale-90',
            value.toLowerCase() === c.toLowerCase() && 'ring-2 ring-[var(--accent)] ring-offset-2 ring-offset-[var(--glass-solid)]',
          )}
          style={{ width: size, height: size, background: display(c) }}
        >
          {value.toLowerCase() === c.toLowerCase() && <Check size={14} color={isLight(display(c)) ? '#000' : '#fff'} strokeWidth={3} />}
        </button>
      ))}
      <label
        className={cx(
          'relative flex cursor-pointer items-center justify-center overflow-hidden rounded-full border border-black/10',
          custom && 'ring-2 ring-[var(--accent)] ring-offset-2 ring-offset-[var(--glass-solid)]',
        )}
        style={{ width: size, height: size, background: custom ? display(value) : 'conic-gradient(red, yellow, lime, cyan, blue, magenta, red)' }}
        title="Custom colour"
      >
        {!custom && <Plus size={14} color="#fff" strokeWidth={3} />}
        <input
          type="color"
          aria-label="Custom colour"
          className="absolute inset-0 cursor-pointer opacity-0"
          value={/^#[0-9a-f]{6}$/i.test(value) ? value : '#000000'}
          onChange={(e) => onChange(e.target.value)}
        />
      </label>
    </div>
  )
}

export function isLight(hex: string) {
  const m = /^#?([0-9a-f]{6})$/i.exec(hex)
  if (!m) return true
  const n = parseInt(m[1], 16)
  const r = (n >> 16) & 255
  const g = (n >> 8) & 255
  const b = n & 255
  return 0.299 * r + 0.587 * g + 0.114 * b > 160
}
