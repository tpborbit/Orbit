import { describe, expect, it } from 'vitest'
import { legStep } from './petArt'

describe('pets walk', () => {
  it('a leg in the air goes forward, and one is always on the ground', () => {
    for (const sp of ['dog', 'penguin'])
      for (let i = 0; i < 12; i++) {
        const a = legStep(sp, 'walk', 'a', i / 12)
        const b = legStep(sp, 'walk', 'b', i / 12)
        expect(Math.min(Math.abs(a.y), Math.abs(b.y))).toBeCloseTo(0)
        const next = legStep(sp, 'walk', 'a', (i + 0.5) / 12)
        // forward: to the right (a foot swings there with a turn to the left)
        if (a.y < -0.5 && next.y < -0.5) expect(next.x - next.deg).toBeGreaterThan(a.x - a.deg)
      }
  })
})
