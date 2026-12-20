import { describe, expect, it } from 'vitest'
import { cornellLines } from './cornell'

describe('Cornell page', () => {
  it('has the title line, the cue column and the summary box on A4', () => {
    const { frame, rules } = cornellLines(595, 842)
    expect(frame).toEqual([
      [24, 72, 571, 72],
      [179, 72, 179, 672],
      [24, 672, 571, 672],
    ])
    expect(rules[0]).toEqual([187, 96, 571, 96])
    expect(rules.filter((r) => r[1] < 672)).toHaveLength(24)
    expect(rules.filter((r) => r[1] > 672).every((r) => r[0] === 24)).toBe(true)
  })
})
