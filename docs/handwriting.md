# My handwriting (design: Orbit-handwriting-font-design.pdf, approved 2026-12-21)

## Data
- Dexie `handwritings` (v9), synced and backed up. Type `Handwriting` in src/features/handwriting/types.ts.
- Glyph coordinates: em units, baseline y = 0, up negative. Guides in the writing box: cap/ascender -0.72, x-height -0.48, baseline 0, descender +0.28.
- Keys: single characters as typed. Thai combining marks (ั ิ ี ึ ื ็ ่ ้ ๊ ๋ ์ ํ ุ ู ฺ) are their own keys with advance 0, drawn in a box whose consonant column ends at x = 0 (marks written over a faint ก). "ำ" = ํ + า (engine composes). "ญ.nofoot" and "ฐ.nofoot" optional.
- Several versions per key (up to 3): engine picks one per occurrence by seed.

## Engine (web, src/features/handwriting/engine.ts)
`handwrite(text, hw, opts) → { strokes, width, height, missing }` in page points, top-left origin.
Wrapping by words (Thai: by grapheme clusters / Intl.Segmenter words when available), newlines kept.
Missing characters: listed in `missing`; the engine leaves a gap (0.55 em) and the editor shows a toast naming them
("Not in your handwriting yet: …"). Never silently dropped.

### Built (engine)
- `handwrite(text, hw, { size, color, width, lineHeight, messiness, seed, tool?, firstBaseline? })` →
  `{ strokes: [{ points: [x,y,p,…], size, color }], width, height, missing, lines }`. Line n's baseline is at
  `firstBaseline + n × lineHeight` (default firstBaseline = 0.8 × size). Pen width = (hw.thickness ?? 0.055) × size.
- Marks: right edge at x = 0 of their box; placed at the consonant's advance × 0.92; tone +0.2 em higher over an
  above-vowel; ป ฝ ฟ ฬ move above-marks 0.16 em left.
- `src/features/handwriting/testHand.ts`: the grid's key lists, same order on every platform: `ENGLISH_KEYS`,
  `THAI_CONSONANTS`, `THAI_LETTERS` (ะ า เ แ โ ใ ไ ๅ ฤ ฦ ฯ ๆ), `THAI_MARKS`, `THAI_DIGITS`, `THAI_EXTRA` (ญ.nofoot, ฐ.nofoot),
  `NUMBER_KEYS`; and `testHandwriting()` — a synthetic hand with every key, for self-tests.

## Web API used by the apps
- Shell command `handwritingSave` {json: Handwriting} / `handwritingDelete` {id}; shell state carries `handwritings` (id, name, counts per tab, glyph keys) for the native Settings and Text tool.
- Editor command `handwrite` {pageId, x, y, width, text, size, color, handwritingId, messiness, fitLines} → the web makes stroke canvasObjects (type 'stroke', one per glyph stroke, grouped) and sends them back as added items, like pictures from the picker.
- Convert view: same command with a long text; pages added after the current one if it doesn't fit.

### Built (web glue) — the exact messages
Shell (src/features/nativeShell/nativeShell.ts):
- state `handwritings`: `[{ id, name, english, englishOf, thai, thaiOf, numbers, numbersOf, keys: string[], isDefault, updatedAt }]` (newest first; no strokes).
- cmd `handwritingSave` `{ handwriting: Handwriting }` (object) or `{ json: "<Handwriting JSON>" }`, optional `requestId`.
  Empty/missing `id` makes a new one. Glyphs are checked (max 3 versions per key, numbers rounded). The first one saved becomes the default.
  → reply `{ kind: 'handwritingSaved', id, requestId }`.
- cmd `handwritingGet` `{ id }` → reply `{ kind: 'handwriting', id, json: "<Handwriting JSON>" | "" }` (for Edit: the grid shows what's written).
- cmd `handwritingDefault` `{ id }` · cmd `handwritingDelete` `{ id }`.

Editor (src/features/nativeEditor/nativeEditor.ts), cmd `handwrite`:
`{ pageId, x, y, width?, text, size, color, handwritingId?, messiness? (0…1, default 0.35), fitLines? (default: on when the page is lined/grid/Cornell), seed?, tool? ('ballpoint'|'fountain'|'pencil'), requestId? }`
(x, y = top-left of the text box on the page, page points; width default = to the right margin).
→ the strokes arrive as normal snapshot messages: `added: [stroke items]` for this page; when the text continues on
new pages, first `pages: [...], focus: pageId, objects: [items on the new pages]`. Then
`handwritten: { requestId, ok: true, strokes, pages, missing, groupId }` (+ a toast for missing letters or new pages).
No handwriting yet → `handwritten: { requestId, ok: false, reason: 'none' }` + toast "Make your handwriting first".
All strokes of one call share `groupId`. Ruled lines: lined first 72 step 24 (36 margins), grid 24/24, Cornell notes
column from 96 (cue + 8 … w − 24) then full width under the summary line; big text uses every 2nd/3rd line.
Self-tests: `ensureTestHandwriting()` (src/features/handwriting/store.ts) saves the synthetic "Test hand" (id `test-hand`, every key) and makes it the default when none is.
Web code can call `placeHandwriting(doc, request, hw?)` from src/features/handwriting/place.ts directly.

## Apps
- iPad: Settings › My handwriting (list, New, Edit), the letter grid sheet (English / ไทย / Numbers & symbols tabs, faint guide letters, big writing box with three guide lines, ×2/×3 versions, recognition check), Text tool panel: Font › My handwriting, Handwriting picker, Fit to lines, Messiness slider, "Convert a block of text…" (Text / Handwriting / Compare).
- Android: the same, natively, S Pen.

## Additions from the iPad side (additive; the native UI relies on these)
- Shell state `handwritings`: `[{ id, name, updatedAt, keys: string[] /* glyph keys written */, counts: { en, th, num } /* keys written per tab */ }]`
  and setting `handwritingDefault` (id or ""). Native reads them from the raw state (no ShellState field needed).
- Shell command `handwritingGet` `{ id }` → `shellReply({ kind: "handwriting", json: <Handwriting JSON> | null })`. The grid sheet edits the full record
  natively and saves the whole thing back with `handwritingSave { json }` (debounced while writing). `handwritingDelete { id }`.
- Shell command `handwritingTestHand` (self-test only): put the synthetic handwriting from `src/features/handwriting/testHand.ts` into the db under
  id `selftest-hand`, name "Test hand", then push state.
- Editor command `handwrite` also carries `reqId`, `replaceId` (the text box it turns into ink, or none) and `preview` (bool). With a `reqId` the web
  does NOT store anything: it answers in editorSnapshots with
  `handwritten: { reqId, items: [<editor item JSON, type "stroke", ownerId of the page, x/y in page points>], missing: string[], width, height, error? }`.
  The native editor commits the items (one undo step, the text box removed in the same step) or, for `preview`, only draws them in the convert sheet.
  Options: `pageId, x, y, width, text, size, color, tool?, handwritingId, messiness (0…1), fitLines (bool), lineHeight?, seed`.
- Grid tabs (keys the native grid writes): English `a–z A–Z`; ไทย `ก–ฮ` (44), `ะ า เ แ โ ใ ไ ๅ ฤ ฦ`, marks `ั ิ ี ึ ื ุ ู ็ ่ ้ ๊ ๋ ์ ํ`, `ญ.nofoot ฐ.nofoot`, `๐–๙`;
  Numbers & symbols `0–9 . , ! ? ( ) : ; - – / % + = " ' & @ # * _`.
  Glyph boxes: em box = writing box height / 1.3, baseline at 72 % of the box height, x from the box's left guide; strokes are the Pencil points
  (x, y, force 0…1). Marks: x = 0 is the right edge of the faint ก the mark is written over; advance 0.
