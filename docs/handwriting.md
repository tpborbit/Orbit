# My handwriting (design: Orbit-handwriting-font-design.pdf, approved 2026-12-21)

## Data
- Dexie `handwritings` (v9), synced and backed up. Type `Handwriting` in src/features/handwriting/types.ts.
- Glyph coordinates: em units, baseline y = 0, up negative. Guides in the writing box: cap/ascender -0.72, x-height -0.48, baseline 0, descender +0.28.
- Keys: single characters as typed. Thai combining marks (ั ิ ี ึ ื ็ ่ ้ ๊ ๋ ์ ํ ุ ู ฺ) are their own keys with advance 0, drawn in a box whose consonant column ends at x = 0 (marks written over a faint ก). "ำ" = ํ + า (engine composes). "ญ.nofoot" and "ฐ.nofoot" optional.
- Several versions per key (up to 3): engine picks one per occurrence by seed.

## Engine (web, src/features/handwriting/engine.ts)
`handwrite(text, hw, opts) → { strokes, width, height, missing }` in page points, top-left origin.
Wrapping by words (Thai: by grapheme clusters / Intl.Segmenter words when available), newlines kept.
Missing characters: listed in `missing`; the engine leaves a gap of the right width and the caller puts those
characters there as a small text item in the Text tool's font. Never silently dropped.

## Web API used by the apps
- Shell command `handwritingSave` {json: Handwriting} / `handwritingDelete` {id}; shell state carries `handwritings` (id, name, counts per tab, glyph keys) for the native Settings and Text tool.
- Editor command `handwrite` {pageId, x, y, width, text, size, color, handwritingId, messiness, fitLines} → the web makes stroke canvasObjects (type 'stroke', one per glyph stroke, grouped) and sends them back as added items, like pictures from the picker.
- Convert view: same command with a long text; pages added after the current one if it doesn't fit.

## Apps
- iPad: Settings › My handwriting (list, New, Edit), the letter grid sheet (English / ไทย / Numbers & symbols tabs, faint guide letters, big writing box with three guide lines, ×2/×3 versions, recognition check), Text tool panel: Font › My handwriting, Handwriting picker, Fit to lines, Messiness slider, "Convert a block of text…" (Text / Handwriting / Compare).
- Android: the same, natively, S Pen.
