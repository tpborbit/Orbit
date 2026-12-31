/* What the plan page says (the iPad's Shell/ShellPlans.swift and SamutPlan.swift, in Google Play's words). Nothing is
 * sold here and no limit is switched on: `live` stays false until the plans open. */

export const live = false

export type PlanItem = 'yearly' | 'monthly' | 'lifetime'

/** the prices shown until a store tells its own */
export const PRICE: Record<PlanItem, string> = { yearly: '฿499', monthly: '฿59', lifetime: '฿790' }

export const PLANS: { item: PlanItem; name: string; per: string; line: string; answers: [boolean, string][] }[] = [
  {
    item: 'yearly',
    name: 'Yearly',
    per: 'a year',
    line: 'Everything, and 20 GB in Samut’s cloud',
    answers: [[true, 'Everything in Samut'], [true, '20 GB in Samut’s cloud'], [true, 'Renews every year. Stop any time']],
  },
  {
    item: 'monthly',
    name: 'Monthly',
    per: 'a month',
    line: 'Everything, and 20 GB in Samut’s cloud',
    answers: [[true, 'Everything in Samut'], [true, '20 GB in Samut’s cloud'], [true, 'Renews every month. Stop any time']],
  },
  {
    item: 'lifetime',
    name: 'Lifetime',
    per: 'once',
    line: 'Everything. Notebooks stay on your devices or in a folder you choose',
    answers: [[true, 'Everything in Samut'], [false, 'No Samut cloud. Notebooks stay on your devices or in a folder you choose'], [true, 'Paid once. Never renews']],
  },
]

export const BENEFITS = [
  'Unlimited notebooks and pages',
  'My handwriting, also as a font for other apps',
  'Handouts and practice sheets',
  'All your Anki decks',
  'Long recordings, written out',
  'Cookie oven and Café',
  'Every pet, widget and your own tapes',
]

const RENEWS = 'Renews by itself until you cancel, at the latest 24 hours before it ends, in Google Play › Payments & subscriptions.'

/** the button under the plans and exactly what would be charged */
export function chosenWords(item: PlanItem): { button: string; fine: string } {
  if (item === 'yearly') return { button: 'Get Yearly', fine: `${PRICE.yearly} a year. ${RENEWS}` }
  if (item === 'monthly') return { button: 'Get Monthly', fine: `${PRICE.monthly} a month. ${RENEWS}` }
  return { button: 'Get Lifetime', fine: `${PRICE.lifetime}, paid once. No subscription.` }
}

/** the row in Settings, as on iPad: only once the plans are open, for the admin, or while trying it */
export const planVisible = (admin: boolean, tryFree: boolean) => live || admin || tryFree

export const planName = (tester: boolean, tryFree: boolean) => (tryFree ? 'Free (trying it)' : tester ? 'Lifetime, a gift' : live ? 'Free' : 'Everything is open')

/** has everything already: nothing to show for sale */
export const planOwns = (tester: boolean, tryFree: boolean) => tester && !tryFree
