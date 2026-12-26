# Flashcards, Exams and Anki (design: Orbit-today-tasks-flashcards-design.pdf, approved 2026-12-21)

Owner changes after the PDF: on Today, the **Flashcards section goes at the bottom**, after every other section.

## Data (unchanged + additive)
- `db.cards` (Flashcard): deck, front, back, due (yyyy-MM-dd), interval, ease, reps, lapses, documentId?, reviewedOn?
  - NEW optional: `frontImages?: string[]`, `backImages?: string[]` (db.files ids), `audio?: string[]` (db.files ids), `source?: 'anki'|'text'|'highlights'|'typed'`.
  - Card text is plain text with line breaks ("• " for list items). Pictures are separate (show below the text).
- Exams are tasks with tag `exam` (unchanged). Study tasks: `description = "exam:<examId>"` → shell task field `forExam`.

- 2026-12-25, optional: `pageId?` (the notebook page it was made from, with documentId: "Where is this from?"), `startedOn?` (the day it was first studied). `Settings.newCardsPerDay?: { [deck]: number }` (0 = all at once; missing = paced to the exam, else 20). They sync and are in backups like the rest of the record; the page also goes through Anki files (a field "Orbit page", used on import only when that notebook is here).
- New cards a day (pace.ts, iPad: ShellPage.cardDecks): only what's *offered* is limited, no schedule is touched. Reviews that are due are always all shown.
- Commands: `cardUnrate` {id} takes back that card's last answer (schedule fields only), `deckPace` {deck, n?}. `cardsInfo.week` = cards on each of the next 7 days.

## Shell state (nativeShell push), NEW field `cardsInfo`
```
cardsInfo: {
  dueToday: number,            // cards due now across all decks
  minutes: number,             // estimate: ~15 s a card, rounded up, ≥1 when dueToday>0
  doneToday: number,           // cards reviewed today
  ring: number,                // 0…1  doneToday / (doneToday + dueToday)
  learntThisWeek: number,      // cards that reached interval ≥ 21 days within 7 days (approx: reviewedOn within 7 days and interval ≥ 21)
  decks: [{ deck, total, due, fresh, learnt, learntFraction, exam: examTaskId|'' , anki: bool, hasPictures: bool }],
  nextExam: { id, title, dueDate, dueTime, days, studied, planned } | null   // the nearest exam not done, for Today's pill
  exams: [{ id, title, dueDate, dueTime, days, studied, planned }]          // coming exams, nearest first (Tasks row)
  past: [{ id, title, dueDate }]                                             // past/done exams (Past exams)
}
```
`cards` (each card) also gains `img: number` (pictures count) and `fi`/`bi`: picture file ids (front/back), `au`: audio ids. Pictures and sounds: command `cardFile` {id} → reply `{ kind: 'cardFile', id, type, data }` (data = base64; cache it natively by id).

## Shell commands (all additive; old ones stay)
- `cardsMakeDeck` {text, deck?} → parses "front :: back" lines; deck name = `deck` or the first front (≤ 40 chars; never merged into an existing deck: "Atropine 2"). Replies toast + `{kind:'deckMade', deck}`.
- `cardsImportFile` {path, name} (a file the native side copied: .apkg .colpkg .txt .csv .tsv, a tagged .pdf with a word table, or a .zip of those) → reply `{ kind:'cardsPreview', fileKind:'anki'|'text', importId, name, total, decks:[{name,count}], pictures, sounds, rows:[[front,back]…≤6], separator?, error? }` (with `error` the sheet shows it instead; the Keep Anki's review progress switch only for fileKind 'anki').
- `cardsImportConfirm` {importId, keepProgress: bool, into: ''|deckName} → replies `{ kind:'cardsImportProgress', importId, done, total }` …, then `{ kind:'cardsImported', importId, added, decks:[…] }` (+ toast).
- `cardsImportCancel` {importId}.
- `deckExport` {deck, format:'apkg'|'text'} → reply `{ kind:'file', name, data(base64) }` (the existing share path).
- `deckShare` {deck} → same as text export (the "front :: back" text) — existing share-a-deck behaviour, now via the file reply.
- `cardsQuiz` stays native (ShellCardQuiz). `studyDeck`/`studyDue` are native screens fed by `cards`.
- `addExam` {title} (exists), `planExam` {id, docs} (exists), `examUpdate` {id, title?, dueDate?, dueTime?}, `examDone` {id, done}, `examLinkDeck` {id, deck} (a deck shown on the exam's page; stored as deck tag on the exam task: tags `deck:<name>`).

## Opening files from other apps
- iPad: declare imported types for extensions `apkg` and `colpkg` (UTImportedTypeDeclarations, conforming to public.data / public.zip-archive; identifiers `com.ponpaul.orbit.anki-apkg`, `com.ponpaul.orbit.anki-colpkg`), add them to CFBundleDocumentTypes (Alternate) and the Files picker types. The web's onOpenFile routes .apkg/.colpkg/.txt/.csv/.tsv opened from Today › Import to the cards preview; opened from another app, Orbit asks "Import as flashcards?" (web SharedPage) and shows the preview.
- Web: `importCardsFile(file)` → preview, `confirmCardsImport(preview, opts, onProgress)`.

## Web (React) — owned by the flashcards-data agent
- Today: next-exam pill by the title; Flashcards (bottom of the page): Study now line with ring, deck card stacks (due badge, learnt bar), ＋ New deck stack, Import link, empty state with flip card + inline "front :: back" field + Import Anki….
- Tasks: Exams row (tiles, ＋ Exam, Plan study, tap → exam details), study tasks labelled "for <exam>".

## Status (web side)
- BUILT and tested (src/features/cards/anki.test.ts): Anki import (anki2/anki21/anki21b, Basic, reversed, cloze, sub-decks, pictures, sounds, progress), text/CSV/TSV import (separator guessed, Anki #headers, Quizlet tab, CSV quotes, header row), .apkg and text export, make deck from lines.
- Shell commands above all implemented in src/features/nativeShell/nativeShell.ts. `examLinkDeck` {id, deck, unlink?}.

## Picture cards, exam plans (24 Dec 2026)
- `cards.cover?: { boxes: [x, y, w, h][], at }` (0…1 of the picture): labels covered on `frontImages[0]`; `at` = the one the card asks for. One picture file is shared by all its cards (`source: 'picture'`) and goes with the last of them. The Anki export draws the boxes into the question's picture.
- Editor command `card-picture` {data (JPEG, base64), cards: [{front, back, side?, box?}], boxes} → deck named after the notebook (Editor/EditorFlashcard.swift).
- Shell `cards[]` gain `src` and `cover`; `cardsInfo.exams[]` gain `missed`, `decks: [{deck, left}]`, `cardsPerDay`.
- `planExam` takes `decks` too ("Practise cards: …" tasks, tag `deck:<name>`). `examCatchUp` moves study tasks left behind to the emptiest days left (studyPlan.ts `catchUp`); it also runs by itself once a day, after that day's sync (autoCatchUp.ts), with an Undo.
