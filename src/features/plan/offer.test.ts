import { describe, expect, it } from 'vitest'
import { live, planName, planOwns, planVisible, PLANS } from './offer'

describe('plans', () => {
  it('are not open yet, so only the admin (or someone trying it) sees them', () => {
    expect(live).toBe(false)
    expect(planVisible(false, false)).toBe(false)
    expect(planVisible(true, false)).toBe(true)
    expect(planVisible(false, true)).toBe(true)
  })
  it('a tester owns everything unless trying it as Free', () => {
    expect(planOwns(true, false)).toBe(true)
    expect(planOwns(true, true)).toBe(false)
    expect(planName(true, false)).toBe('Lifetime, a gift')
    expect(planName(false, false)).toBe('Everything is open')
  })
  it('asks the same three questions of each plan', () => {
    expect(PLANS.map((p) => p.answers.length)).toEqual([3, 3, 3])
  })
})
