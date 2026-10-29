/* Settings → Appearance: heading font and text font, each shown in its own typeface. */
import { useEffect } from 'react'
import type { FontChoice } from '../../db/types'
import { FONT_CHOICES, loadFont, normalizeFont } from '../../lib/fonts'
import { cx } from '../../lib/util'

export function FontPicker({ label, value, onChange, sample, heading }: { label: string; value: FontChoice; onChange: (f: FontChoice) => void; sample: string; heading?: boolean }) {
  // load the fonts so each option shows its real look (only while Settings is open)
  useEffect(() => {
    FONT_CHOICES.forEach((f) => void loadFont(f.id))
  }, [])
  return (
    <div className="grid grid-cols-2 gap-2 sm:grid-cols-3 lg:grid-cols-4" role="radiogroup" aria-label={label}>
      {FONT_CHOICES.map((f) => {
        const on = normalizeFont(value) === f.id
        return (
          <button
            key={f.id}
            role="radio"
            aria-checked={on}
            aria-label={`${label}: ${f.label}`}
            onClick={() => onChange(f.id)}
            className={cx('glass-control flex min-h-[64px] flex-col items-start justify-center rounded-[12px] border px-3 py-2 text-left', on ? 'border-[var(--accent)] bg-[var(--accent-soft)]' : 'hairline')}
          >
            <span className={cx('truncate leading-tight', heading ? 'text-[19px] font-bold' : 'text-[16px]')} style={{ fontFamily: f.stack || (heading ? 'var(--font-heading)' : 'var(--font-sans)') }}>
              {sample}
            </span>
            <span className="mt-0.5 text-[11px] leading-tight text-[var(--text-2)]">
              <span className="font-semibold">{f.label}</span> · {f.kind}
              {!f.thai && <span className="text-[var(--text-3)]"> · Thai: system</span>}
              {f.display && !heading && <span className="text-[var(--text-3)]"> · best for titles</span>}
            </span>
          </button>
        )
      })}
    </div>
  )
}
