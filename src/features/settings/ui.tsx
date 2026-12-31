/* Settings as on the iPhone and iPad (Shell/ShellSettings.swift): pages of groups of rows. Each row carries the words
 * it's found by, so "Search settings" shows the working rows themselves. */
import { Check, ChevronRight } from 'lucide-react'
import type { ReactNode } from 'react'
import { PaperSegmented, PaperToggle } from '../../app/paper'
import { openMenu } from '../../app/paper/Menu'

export interface Row {
  key: string
  words: string
  el: ReactNode
  /** draws itself (no padded row around it) */
  bare?: boolean
}
export interface Group {
  title?: string
  footer?: string
  rows: Row[]
}
export interface Page {
  id: string
  title: string
  hint: string
  icon: ReactNode
  tint: string
  status: string
  groups: Group[]
  /** a page reached from another one (not in the list) */
  parent?: string
}

const Text = ({ label, sub }: { label: ReactNode; sub?: ReactNode }) => (
  <span className="st-text">
    <span className="st-label">{label}</span>
    {sub && <span className="st-sub">{sub}</span>}
  </span>
)

const row = (label: string, extra: string, el: ReactNode): Row => ({ key: label, words: `${label} ${extra}`, el })

export const toggleRow = (label: string, sub: string | undefined, on: boolean, set: (v: boolean) => void): Row =>
  row(label, sub ?? '', (
    <div className="st-row">
      <Text label={label} sub={sub} />
      <PaperToggle on={on} onChange={set} label={label} />
    </div>
  ))

type Opts = Array<[string, string]>

export const segmentRow = (label: string, sub: string | undefined, options: Opts, value: string, set: (v: string) => void): Row =>
  row(label, `${sub ?? ''} ${options.map((o) => o[1]).join(' ')}`, (
    <div className="st-row st-wrap">
      <Text label={label} sub={sub} />
      <PaperSegmented label={label} value={value} onChange={set} options={options.map(([v, l]) => ({ value: v, label: l }))} />
    </div>
  ))

export const menuRow = (label: string, sub: string | undefined, options: Opts, value: string, set: (v: string) => void): Row =>
  row(label, `${sub ?? ''} ${options.map((o) => o[1]).join(' ')}`, (
    <div className="st-row">
      <Text label={label} sub={sub} />
      <button
        type="button"
        className="st-pill"
        aria-haspopup="menu"
        aria-label={`${label}: ${options.find((o) => o[0] === value)?.[1] ?? ''}`}
        onClick={(e) => openMenu(e.currentTarget, options.map(([v, l]) => ({ label: l, checked: v === value, onClick: () => set(v) })), label)}
      >
        {options.find((o) => o[0] === value)?.[1] ?? value}
      </button>
    </div>
  ))

export const buttonRow = (label: string, sub: string | undefined, button: string, onClick: () => void, danger = false, testid?: string): Row =>
  row(label, `${sub ?? ''} ${button}`, (
    <div className="st-row">
      <Text label={label} sub={sub} />
      <button type="button" className={`st-pill st-act${danger ? ' st-danger' : ''}`} onClick={onClick} data-testid={testid}>
        {button}
      </button>
    </div>
  ))

export const linkRow = (label: string, sub: string | undefined, onClick: () => void, value?: string): Row =>
  row(label, `${sub ?? ''} ${value ?? ''}`, (
    <button type="button" className="st-row st-press" onClick={onClick}>
      <Text label={label} sub={sub} />
      {value && <span className="st-value">{value}</span>}
      <ChevronRight size={16} className="st-chev" aria-hidden />
    </button>
  ))

export const infoRow = (label: string, value: string, testid?: string): Row =>
  row(label, value, (
    <div className="st-row">
      <span className="st-label st-grow">{label}</span>
      <span className="st-value" data-testid={testid}>{value}</span>
    </div>
  ))

export const choiceRow = (label: string, sub: string, icon: ReactNode, on: boolean, pick: () => void): Row =>
  row(label, sub, (
    <button type="button" className="st-row st-press" role="radio" aria-checked={on} onClick={pick}>
      <span className={`st-choice-icon${on ? ' st-on' : ''}`}>{icon}</span>
      <Text label={label} sub={sub} />
      <span className={`st-radio${on ? ' st-on' : ''}`}>{on && <Check size={14} strokeWidth={3} />}</span>
    </button>
  ))

export const viewRow = (key: string, words: string, el: ReactNode): Row => ({ key, words, el, bare: true })
