/* The plans (the iPad's Shell/ShellPlans.swift): three columns to compare on a wide or sideways screen, a list on an
 * upright phone. Nothing is sold here: the button says so. */
import { BookCopy, Check, CircleCheck, Circle, Coffee, EyeOff, Images, LibraryBig, Minus, Quote, Signature, Sparkles } from 'lucide-react'
import { useEffect, useState } from 'react'
import { PaperButton, PaperSheet, PaperToggle } from '../../app/paper'
import { isAndroidApp } from '../../native'
import { BENEFITS, chosenWords, planName, planOwns, PLANS, PRICE, type PlanItem } from './offer'
import './plan.css'

const SITE = 'https://orbit-app-pb-e2c0.vercel.app'
const ICONS = [LibraryBig, Signature, EyeOff, BookCopy, Quote, Coffee, Images]

/** the sheet is wide when the screen is on its side (a phone's fills it) */
function sheetWidth() {
  const w = window.innerWidth
  const h = window.innerHeight
  if (w > h && w >= 900) return Math.min(960, w - 80)
  if (w > h && h < 500) return w
  return 560
}

export function PlanSheet({ open, onClose, tester, tryFree, onTryFree }: { open: boolean; onClose: () => void; tester: boolean; tryFree: boolean; onTryFree?: (v: boolean) => void }) {
  const [width, setWidth] = useState(sheetWidth)
  const [chosen, setChosen] = useState<PlanItem>('yearly')
  const [note, setNote] = useState('')
  useEffect(() => {
    const on = () => setWidth(sheetWidth())
    window.addEventListener('resize', on)
    return () => window.removeEventListener('resize', on)
  }, [])
  const columns = Math.min(width, window.innerWidth) >= 660
  const owns = planOwns(tester, tryFree)
  const words = chosenWords(chosen)
  const notYet = `Nothing is sold yet. ${isAndroidApp ? 'Google Play' : 'The store'} opens it when the plans start. Nothing was charged.`
  return (
    <PaperSheet open={open} onClose={onClose} title="Your plan" width={width} testid="plans">
      <div className={`pl ${columns ? 'pl-wide' : ''}`}>
        <Sparkles className="pl-icon" size={32} aria-hidden />
        <h3 className="pl-title">Everything in Samut</h3>
        <p className="pl-why">{owns ? `You have ${planName(tester, tryFree)}.` : 'Writing and planning are free. A plan opens the rest.'}</p>
        {owns ? (
          <p className="pl-why">It’s a thank-you for testing Samut, with a year of 20 GB in its cloud.</p>
        ) : (
          <>
            <div className="pl-plans" role="radiogroup" aria-label="Plan">
              {PLANS.map((p) => (
                <button key={p.item} type="button" role="radio" aria-checked={chosen === p.item} className="pl-card" data-testid={`plans-${p.item}`} onClick={() => (setChosen(p.item), setNote(''))}>
                  <span className="pl-ring">{chosen === p.item ? <CircleCheck size={22} /> : <Circle size={22} />}</span>
                  <span className="pl-name">{p.name}</span>
                  <span className="pl-cost">
                    <strong>{PRICE[p.item]}</strong>
                    <small>{p.per}</small>
                  </span>
                  {columns ? (
                    <span className="pl-answers">
                      {p.answers.map(([yes, a]) => (
                        <span key={a} className={yes ? '' : 'pl-no'}>
                          {yes ? <Check size={15} aria-label="Yes" /> : <Minus size={15} aria-label="No" />}
                          <span>{a}</span>
                        </span>
                      ))}
                    </span>
                  ) : (
                    <span className="pl-line">{p.line}</span>
                  )}
                </button>
              ))}
            </div>
            {note && (
              <p className="pl-note" role="status">
                {note}
              </p>
            )}
            <PaperButton variant="primary" className="pl-go" data-testid="plans-buy" onClick={() => setNote(notYet)}>
              {words.button}
            </PaperButton>
            <p className="pl-fine">{words.fine}</p>
            <ul className="pl-box">
              {BENEFITS.map((b, i) => {
                const Icon = ICONS[i]
                return (
                  <li key={b}>
                    <Icon size={17} aria-hidden />
                    {b}
                  </li>
                )
              })}
            </ul>
            <p className="pl-fine">If you stop, everything you wrote stays yours to open and export.</p>
          </>
        )}
        <div className="pl-links">
          <button type="button" data-testid="plans-restore" onClick={() => setNote(`Nothing to restore. No plan was found for the Google Play account of this ${window.innerWidth >= 600 ? 'tablet' : 'phone'}.`)}>
            Restore purchase
          </button>
          <button type="button" onClick={() => window.open(`${SITE}/terms.html`, '_blank')}>
            Terms
          </button>
          <button type="button" onClick={() => window.open(`${SITE}/privacy.html`, '_blank')}>
            Privacy
          </button>
        </div>
        {owns && note && (
          <p className="pl-note" role="status">
            {note}
          </p>
        )}
        {onTryFree && (
          <div className="pl-box pl-try">
            <span>
              <strong>Try as a Free user</strong>
              <small>Only on this device. Shows the plans as someone new sees them; nothing is locked.</small>
            </span>
            <PaperToggle on={tryFree} onChange={onTryFree} label="Try as a Free user" />
          </div>
        )}
      </div>
    </PaperSheet>
  )
}
