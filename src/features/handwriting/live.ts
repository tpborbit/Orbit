/**
 * Typing in My handwriting: the ink of the words so far, for each key press (iPad: EditorLiveInk.swift).
 *
 * The layout is `arrange`, the same one that puts the ink on the page when the text box closes. An answer has to be
 * small to be quick, so each letter's strokes are sent once and after that only where the letter is.
 */
import { db } from '../../db/db'
import type { DocPage } from '../../db/types'
import { arrange, type HandwriteRequest } from './place'
import { handwritingFor } from './store'
import type { Handwriting } from './types'

export interface LiveRequest extends HandwriteRequest {
  /** one open text box; another one starts from nothing */
  session: string
  /** given back with the answer */
  seq: number
}

export interface LiveAnswer {
  session: string
  seq: number
  ok: boolean
  /** (everything below is from the text box's top-left, in page points) the first line's baseline, and between lines */
  first?: number
  lineHeight?: number
  /** letter size */
  size?: number
  /** letters not sent before: id → pen width, then each stroke's x, y, pressure… from the letter's origin */
  shapes?: Record<string, { size: number; strokes: number[][] }>
  /** each written letter: at, end (UTF-16), line, x, y, shape */
  letters?: number[][]
  /** letters not written yet, in the plain font */
  texts?: Array<{ at: number; end: number; line: number; x: number; y: number; width: number; text: string; size: number }>
  /** the caret before each UTF-16 unit and after the last: line, x, line, x… */
  carets?: number[]
  /** each line's right end */
  lineEnds?: number[]
}

const r2 = (v: number) => Math.round(v * 100) / 100

export class LiveHand {
  private session = ''
  private page?: DocPage
  private hand?: Handwriting
  private handId?: string
  private checked = 0
  /** what each letter sent looks like → its id */
  private ids = new Map<string, number>()

  private docId: string

  constructor(docId: string) {
    this.docId = docId
  }

  /** the handwriting is read again for the next answer */
  forget() {
    this.hand = undefined
  }

  async answer(req: LiveRequest): Promise<LiveAnswer> {
    if (req.session !== this.session) {
      this.session = req.session
      this.ids = new Map()
      this.page = undefined
      this.hand = undefined
    }
    this.page ??= (await db.documents.get(this.docId))?.pages.find((p) => p.id === req.pageId)
    if (!this.hand || this.handId !== req.handwritingId) {
      this.hand = await handwritingFor(req.handwritingId)
      this.handId = req.handwritingId
      this.checked = Date.now()
    } else if (Date.now() - this.checked > 2000) {
      // changed meanwhile (another device, Edit letters)? found out without holding up this key
      this.checked = Date.now()
      void handwritingFor(req.handwritingId).then((h) => {
        if (h?.updatedAt !== this.hand?.updatedAt) this.hand = undefined
      })
    }
    if (!this.hand || !this.page) return { session: req.session, seq: req.seq, ok: false }
    return this.layOut(req, this.hand, this.page)
  }

  layOut(req: LiveRequest, hand: Handwriting, page: DocPage): LiveAnswer {
    const { r, size, lineHeight, first, x, shift } = arrange(req, hand, page, true)
    const places = r.places!
    const dx = (line: number) => x - req.x + shift(line)
    const shapes: NonNullable<LiveAnswer['shapes']> = {}
    const how = [hand.id, hand.updatedAt, size, req.seed, req.messiness, req.tool].join('|')
    const letters = places.letters.map((l) => {
      const key = `${how}|${l.look}`
      let id = this.ids.get(key)
      if (id === undefined) {
        id = this.ids.size + 1
        this.ids.set(key, id)
        const strokes = r.strokes.slice(l.from, l.to)
        shapes[id] = { size: strokes[0]?.size ?? 1, strokes: strokes.map((s) => s.points.map((v, i) => (i % 3 === 0 ? r2(v - l.x) : i % 3 === 1 ? r2(v - l.y) : v))) }
      }
      return [l.at, l.end, l.line, r2(l.x + dx(l.line)), r2(l.y + first - req.y), id]
    })
    return {
      session: req.session,
      seq: req.seq,
      ok: true,
      first: first - req.y,
      lineHeight,
      size,
      shapes,
      letters,
      texts: (r.texts ?? []).map((t) => ({ at: t.at, end: t.end, line: t.line, x: t.x + dx(t.line), y: t.y + first - req.y, width: t.width, text: t.text, size: t.size })),
      carets: places.carets.flatMap(([line, cx]) => [line, r2(cx + dx(line))]),
      lineEnds: places.lineEnds.map((e, line) => r2(e + dx(line))),
    }
  }
}
