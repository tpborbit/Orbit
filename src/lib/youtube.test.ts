import { describe, expect, it } from 'vitest'
import { parseYouTubeId } from './youtube'

describe('parseYouTubeId', () => {
  const id = 'dQw4w9WgXcQ'
  it.each([
    [`https://www.youtube.com/watch?v=${id}`],
    [`https://youtube.com/watch?v=${id}&t=42s&list=PL123`],
    [`https://m.youtube.com/watch?v=${id}`],
    [`https://music.youtube.com/watch?v=${id}`],
    [`https://youtu.be/${id}`],
    [`https://youtu.be/${id}?si=abc`],
    [`https://www.youtube.com/shorts/${id}`],
    [`https://www.youtube.com/embed/${id}?rel=0`],
    [`https://www.youtube.com/live/${id}`],
    [`youtube.com/watch?v=${id}`],
    [`  ${id}  `],
  ])('accepts %s', (u) => expect(parseYouTubeId(u)).toBe(id))

  it.each([
    [''],
    ['hello'],
    ['https://example.com/watch?v=dQw4w9WgXcQ'],
    ['https://youtube.com.evil.com/watch?v=dQw4w9WgXcQ'],
    ['javascript:alert(1)'],
    ['https://www.youtube.com/watch?v=short'],
    ['https://www.youtube.com/watch?v=dQw4w9WgXcQ"><script>'],
    ['https://www.youtube.com/channel/UCabc'],
    ['ftp://youtube.com/watch?v=dQw4w9WgXcQ'],
  ])('rejects %s', (u) => expect(parseYouTubeId(u)).toBeNull())
})
