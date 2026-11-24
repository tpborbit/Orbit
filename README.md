# Orbit

An iPad‑first productivity workspace: infinite handwritten canvas, PDF planner import & annotation, tasks/projects/goals, a Pomodoro focus timer, a Study With Me video library, a daily/weekly/monthly planner, notes and analytics — in an Apple‑inspired “Liquid Glass” interface.

Everything runs in the browser and is stored **locally on the device** (IndexedDB). There is no account and nothing is uploaded.

---

## 1. Run it

Requirements: Node.js 20+ (tested with 22).

```bash
npm install
npm run dev          # http://localhost:5173
npm run build        # production build → dist/
npm run preview      # serve the production build (offline mode only works here, not in dev)
```

Checks:

```bash
npm run typecheck    # TypeScript (strict)
npm test             # unit tests (Vitest)
npx playwright install chromium   # once
npm run test:e2e     # end-to-end acceptance tests (Playwright; starts the dev server itself)
```

## 2. Test on your iPad (no cable needed)

1. Go to <https://vercel.com>, sign in with GitHub, **Add New → Project → import `PonPaul/OrbitApp`**.
2. Keep the detected defaults (Framework: Vite, Build: `npm run build`, Output: `dist`) and press **Deploy**.
3. Open the `https://….vercel.app` link in **Safari on the iPad**.
4. Optional: **Share → Add to Home Screen** for a full‑screen app that also opens offline.

Every `git push` to `main` redeploys automatically. Any static host works (Cloudflare Pages, Netlify, GitHub Pages) because the app uses relative paths and hash routing.

> Vercel’s free “Hobby” plan is for personal / non‑commercial use. Check their current terms before a commercial launch.

**Important:** data lives in the browser on that device. The iPad and your computer have separate data. Use **Settings → Back up everything** to download a `.zip`, and **Restore** to move it.

### Android app (phones and tablets)

The same web build wrapped by Capacitor (`android/`, `capacitor.config.ts`). Every push to `main` builds a **test APK** (`.github/workflows/android.yml`) and attaches it to the GitHub release **android-test** → `Orbit-test.apk`. On the Android device: download it, open it, allow installing from that source. Newer test APKs install over older ones (shared test key `android/app/debug.keystore`, not for Google Play).

- **Open with Orbit / Share → Orbit:** a PDF or picture opens “where should it go?” (`src/features/share/ImportTargetDialog.tsx`): into the notebook that's open (before / after the current page, or at the end), or a new document in a chosen folder (pictures: a one-page notebook, or a typed note); links/text → the Shared screen (`native/orbit-native/android`, `src/native/index.ts`).
- **Sign-in** comes back through `com.ponpaul.orbit://auth` (same as the iPad app).
- **Background sync:** leaving the app uploads and syncs at once (iPad: asks iPadOS for ~30 s via a background task). Android also has Settings → Account & sync → **Keep syncing in the background** (on by default): a `dataSync` foreground service (`OrbitSyncService`) with an "Orbit is syncing" notification keeps the app alive so the web app's 30 s sync keeps running; Android 15+ caps this at ~6 h/day. Google Play needs a foreground-service declaration (Play Console → App content) for it.
- **Image tool** uses Android’s own photo picker (no photo permission; Google Play restricts broad photo access). The iPad photo strip and Pencil double-tap are iPad-only.
- **Device calendars (iPad + Android):** Settings → Calendars → Connect. Shows the calendars already on the device (iCloud, Google, Samsung, Outlook / work Exchange) in Planner and Home; edits and new events are written back to that calendar (`src/features/calendar/`, native `calendar*` methods in `orbit-native`). Read live per device, never copied into Orbit's sync. Repeating events are view-only (edit them in the calendar app). Test hook: `window.__orbitCalendarMock` (`e2e/calendars.spec.ts`).
- **Fast PDF pages (iPad + Android):** pages are drawn by the device's PDF engine (PDFKit / PdfRenderer) instead of pdf.js and kept as JPEGs in the app cache (oldest removed past 600 MB), so reopening a notebook needs no drawing. The PDF is copied once into the app's files. pdf.js stays for text, search, links and as the fallback (`src/pdf/nativePdf.ts`, `OrbitNativePlugin+PDF.swift`, `OrbitPdf.java`; test hook `window.__orbitPdfMock`).
- **Google Play bundle:** Actions → “Android app” → Run workflow → tick “Google Play bundle” (needs the `ANDROID_UPLOAD_*` secrets listed at the top of the workflow).
- Build locally: `npm run build && npx cap sync android && cd android && ./gradlew assembleDebug` (needs JDK 21 + Android SDK, or open `android/` in Android Studio).

## 3. What’s implemented

| Area | Status |
|---|---|
| Toolbar | Three fixed sections: tools (only part that scrolls) · active tool’s colours & sizes (fixed width, nothing jumps) · undo/redo/settings (always reachable). One Pen button — tap again to choose fountain/ballpoint/brush. Three size slots per tool (tap the selected slot again to adjust it), editable colour palette with an in‑app colour picker. Show/hide/reorder tools from the toolbar’s settings button or Settings. The toolbar shrinks/grows to fit the tools you keep |
| Liquid Glass design system | Shared tokens + `GlassToolbar/Sidebar(nav)/Panel/Button/Popover/Dialog/SegmentedControl/FloatingDock/Inspector/Toast`; light/dark/system plus accent colours (blue, pastel pink, lavender, mint, peach, teal, graphite); reduce transparency & motion; solid fallback without `backdrop-filter` |
| Navigation | Home, My Workspace, Planner, Tasks, Projects (+Goals), Focus, Study With Me, Notebooks & Docs (+Notes), Analytics, Settings. Sidebar on iPad/desktop, floating dock on phones, full‑screen editors |
| Infinite canvas | Pan (finger/trackpad/space‑drag), pinch & ctrl‑wheel zoom, **two‑finger tap = undo, three‑finger tap = redo** (boards and documents), zoom to fit / selection / 100 %, minimap, dotted/lined/grid/plain paper in white/cream/dark/glass, snap‑to‑grid or alignment guides, **finger tap on a shape, image or text box selects it in any tool** (handles + a style bar; the Pencil touching empty paper goes straight back to writing), one Select button with **Box** or **Lasso** mode (tap it again to switch; drag anywhere inside a selection to move it), move / resize / rotate, group/ungroup, lock, z‑order, duplicate, copy/paste (incl. images from clipboard), delete, undo/redo (200 steps), drag‑and‑drop images, export as PNG |
| Style bar | Appears under the selection: shapes — line/fill colour, width, dashed, opacity; images — **crop**, **replace**, opacity; text — font, size, colour; ink — colour; link button for all |
| Audio recording | Mic button in the toolbar: record a lecture while you write (Notability‑style). Playback bar with scrubber and 0.75–2× speed; ink written later than the playback position is faded, and a finger tap on ink jumps the audio to (just before) when it was written. Recordings are stored on the device (audio in the files table, `recordings` table, schema v3) and included in backups. A red pill shows when recording continues on another screen |
| Laser pointer | Toolbar laser (K), Pencil only (a finger scrolls). **Fade**: the trail fades in ~0.7 s. **Stay**: everything you point at stays while you keep using the Pencil and fades together ~2 s after the last stroke. Never saved |
| Stickers & GIFs | + menu → Stickers & GIFs, or the sticker button (toolbar, customisable). **Orbit stickers**: original built‑in packs (labels, washi tape, arrows & marks, study icons, emoji), each stored once and reused. **My stickers**: import PNG/GIF/WebP/JPEG; hold any image on a page → Save to My stickers; Edit to delete. **GIFs**: GIPHY search/trending (needs a free GIPHY API key, entered once); chosen GIFs are downloaded into My stickers so they work offline. Animated GIFs play on the page (gifuct-js); PDF export uses the first frame. Schema v4 `stickers` table, included in backups |
| Colour palette | Tap the rainbow **+** at the end of the palette (or tap the selected colour again — same panel in edit mode: presets, custom colours and the picker change that colour, Save replaces it, Remove deletes it; nothing is added): **Palette sets** (switch, New set = copy of the current palette, rename, delete; pen and highlighter have their own sets), **Presets** (33 swatches; ✓ = already in the palette, tap to use), **Your custom colours** (every custom colour you've added, newest first, up to 24), and a **Custom** picker. No limit on palette size. **Hold a colour ~0.4 s and drag** to move it (the toolbar and palette row are locked still while you drag); tap the selected colour to edit or remove it. Stored with tool options on the device |
| Folders: drag & defaults | **Hold a document ~0.4 s and drag** it onto a folder to move it; drop on a level in the folder path (e.g. *All documents*) to move it up. In Select mode, dragging a picked document moves all picked ones. **New notebook** and **Import PDF** start in the folder you're browsing (full path shown, e.g. *Year 1 / Physics*) and can be changed before creating |
| Cute mode | Settings → Appearance → **Cute mode**: rounded font (SF Pro Rounded on Apple devices, bundled Nunito elsewhere), chunkier round icons, pill‑shaped buttons/controls, rounder cards, pastel switches. Own pastel accent (bubblegum pink, lilac, mint, peach, sky, lemon); turning it off restores your normal accent |
| Custom icons | Settings → **Icons**: tap any sidebar item or toolbar tool to swap its icon for an Orbit study icon, an emoji, or your own picture (**Import image…**, downscaled to 512 px; GIFs keep animating); *Use default* / *Reset all icons*. Library: folder ••• → **Change icon…** (shown on the folder), document ••• → **Set cover…** (picture fills the cover, icon sits on a soft card; *Show first page* to undo). Stored in settings / on the folder or document; images in the files table (backed up) |
| Desk pets | Cute mode → **Desk pets**: pick any mix of 14 original pets (SVG, drawn in code) — cats: Ginger, Siamese, Oreo (tuxedo), Persian; dogs: Shiba, Siberian husky, Pomeranian, Golden retriever, Pug, Chihuahua, Maltese, Poodle; plus Goose and Penguin (waddles). Each breed has its own size and pace. They wander the screen — walk, pause, nap (the cat naps most). Tap one for a reaction; hold and drag to carry it anywhere (flustered > < face, dangling legs, the goose flaps and honks); dropped pets hop with hearts and keep walking at that height (positions remembered per device). Apple Pencil passes straight through a pet to the page underneath. Reduce motion keeps them still |
| Freehand crop | Tap an image → **Crop** → **Freehand**: trace around the part to keep; a dashed (marching‑ants) line follows your finger/Pencil, closes when you let go and dims everything outside. Draw again to redo. Stored as a polygon on the image (`clip`, natural pixels) with the crop box set to its bounds, so the original is kept and **Reset** undoes it. Shown clipped on the page and exported to PDF as a transparent cut‑out |
| Add pages | Sidebar **+** or ••• → **Add pages…**: background (blank, lined, dotted, grid, or **Same as this** — a clean copy of this PDF page without your writing), size (same as this page, A4, A5, B5, US Letter, US Legal, 4:3 tablet, 16:9 slide, square) and orientation, before/after this page or at the end, 1–20 at once |
| Export, share, print, present | ••• → **Export, share or print…**: pages (all, this page, a range like `1-3, 5`, selected or flagged pages); include annotations and/or the page background (off = your writing on white; annotations off = a clean copy); PDF (standard vectors or flattened) or PNG images (several pages zipped). After building: **Download**, **Share…** (AirDrop/Files/Mail where supported), **Print** (iPad: via the share sheet), **Open**. **Present** (also in •••): full‑screen pages, swipe/tap sides/arrow keys to move, Pencil or mouse‑drag draws a fading laser, Esc/✕ to leave |
| Invert colours | ••• menu in a document: dark pages with light text/ink, hue kept (red stays red); pictures embedded in the PDF keep their real colours (detected from the page's drawing operations); highlighter and inserted images unchanged; view only — exports keep the original colours |
| Multi-select | Library: Select → tick documents → Move to folder, Favourite, Link to task, Delete. Page sidebar: Select → tick pages → Flag, Copy, Export (just those pages), Link to task, Delete |
| Flagged pages | Flag a page from its ••• menu or with multi‑select; the library's “⚑ Flagged pages” filter lists flagged pages from every document |
| Open documents | Recently opened documents (like Goodnotes tabs) in the app sidebar and in the editor's side panel (“Open” tab), with close buttons |
| Task links | Tasks can link to several documents/pages (from the library or page multi-select); the task shows them with Open buttons |
| Press & hold | Hold with a finger (any tool), the Pencil in Select mode, or right‑click. On an item: Cut, Copy, Duplicate, Add/Edit link, Comment, Delete (+ Open link / Open comment). On empty space: Paste (items, or copied text as a text box), Add comment. On PDF text, holding selects the nearest word (thumb‑friendly, ~22 px tolerance); pages with no text layer say so. Linked items show a blue badge; tap with a finger to open (web address or a page of the document). Comments are pins you tap to read/edit; they are not printed in exports |
| Object types | Pen / pencil / highlighter ink, text (7 fonts incl. handwritten/marker, size, bold/italic), heading, sticky note, callout, checklist, rectangle/ellipse/line/arrow/triangle & polygon, images, connectors, and live widgets: task, project, goal, note, document link, PDF page, calendar, focus timer, habit tracker |
| Handwriting | Ink is smoothed with a curve through every Pencil sample (round letters stay round, no corners on fast strokes); live ink is drawn immediately and extended with the browser’s predicted Pencil points where available (lower lag). Fountain (thickness varies with direction + pressure), ballpoint (uniform), brush (strong pressure/speed variation) plus pencil and highlighter. **Hold to shape:** pause at the end of a stroke (~0.5 s) to turn it into a clean line, rectangle, circle/ellipse, triangle or polygon; a held line’s ends snap to nearby shape corners/edges to connect them; Pointer Events with coalesced points, Apple Pencil pressure, perfect‑freehand smoothing, three input modes (Pencil writes & finger navigates / Pencil only / finger draws), palm rejection (touches ignored while the Pencil is down, large contacts ignored), whole‑stroke and partial eraser that edit the stroke data; the eraser also removes shapes |
| PDF planners | Import via Files picker or drag‑drop, validation (type/size/corrupt/password), title + page count + previews, import as planner / workspace document / pages on a board, progress & cancel. Search words in the PDF’s text with highlights and page jumps (handwriting/scans not searchable). **Select PDF text**: hold on a word, drag the handles, then **Look Up** (Wiktionary definition + Wikipedia summary + web search / translate EN↔TH), Copy (system clipboard + paste into Orbit as a text box), Highlight, Link or Comment. Look Up is also in a text box’s press‑and‑hold menu; it needs the internet and sends the looked‑up text to Wikimedia. **Copy / paste pages** (with their ink) within a document or into another notebook/PDF — from the page thumbnail or the ••• menu. Notebook‑style scrolling (one finger, momentum, pages stay centred, stops at first/last page) and a draggable page scrollbar. Pages render on demand at zoom‑appropriate resolution; large files are range‑read from storage (not loaded fully into memory). Original size, rotation and order preserved. Annotations stored per page in page coordinates. Internal & web links work (tap with finger / select / hand tool). Thumbnails (hold a page and drag to reorder; one ••• menu per page for move/copy/paste/remove), page number jump, add template pages, reorder, remove (annotations follow their page), rename, favourite, duplicate, link to project/date, delete with confirmation |
| PDF export | **Standard**: original pages untouched + ink/highlights/shapes/images as vectors, text & widgets as ~216 dpi images. **Flattened**: each page as a 200 dpi image. The imported original is never overwritten |
| Notebooks | Blank/lined/dotted/grid notebooks in A4, Letter, A5 or 4:3, white/cream/dark paper |
| Folders | Nested folders for PDFs and notebooks: create, rename, colour, move (“Move to folder…”), breadcrumb navigation, choose a folder when importing; deleting a folder keeps its documents (moved up one level). Search and filters cover all folders |
| Tasks | Inbox, Today, Upcoming, Overdue, All, Completed, By project; search, sort, priority/tag filters; due date/time, scheduled block, estimate, actual time, project, subject, tags, subtasks, recurrence, link to a planner page |
| Projects & goals | Status, dates, colour/icon, milestones, notes, linked boards/documents/notes; progress = done ÷ tasks. Goals measured by linked projects (average) or a number you update |
| Focus | 25/5, 50/10 and custom presets, long break cadence, auto‑start, chime, optional notifications; task/project link; timestamp‑based timer that survives navigation, background tabs and reloads; per‑day history |
| Café mode | Focus → ☕ Café: order a drink (6 drinks), pick a size = session length (Tall 25 / Grande 45 / Venti 60 min / Unlimited), name on the cup, “I will…” (or link an Orbit task), then focus in an illustrated café whose window follows the real time of day. The cup drains as time passes; café regulars work at nearby tables; generated ambience (café chatter, rain, fireplace — no audio files) plus music from your Study With Me videos. Ends with “Good job!”, a did‑you‑do‑it check (ticks the linked task), break or next cuppa. Runs on Orbit’s focus timer, so sessions appear in the focus log and analytics. Inspired by cafe.pauwee.com; all artwork and sound are original |
| Study With Me | 7 default + custom categories, add by URL (watch, youtu.be, Shorts, embed, live), safe id validation, optional title lookup via YouTube oEmbed, favourites, playlists (reorder, play all), search/filter/sort, official YouTube player with error messages and an always‑visible “Open on YouTube” link, floating player that keeps playing across screens, with Play/Pause in its title bar (works while minimised; iPad needs one tap on the video itself the first time) — drag its handle with a finger to move it; position is remembered |
| Planner | Day (schedule with events vs. scheduled task blocks — hold a box and drag to move it, hold its top/bottom edge to change start/end, 15‑min steps; priorities, deadlines, habits, notes, focus log, linked documents, per‑day canvas), Week, Month; habits; device time zone |
| Notes | Markdown (safe renderer), tags, favourites, search, project link, links to tasks/boards/documents, place on a board |
| Analytics | 7/30/90‑day or custom range: tasks completed, on‑time completion, focus time, sessions, daily charts, project progress, habit consistency, estimate vs actual — each with its formula explained |
| Data | Versioned IndexedDB schema, autosave with visible status, failed writes retried and shown, flush on app switch, backup/restore (.zip incl. original files), delete‑all with typed confirmation, offline app shell (service worker) |

### Verified by automated tests

`e2e/` (Playwright, Chromium) — all passing at the time of writing:

- **Canvas:** create board, pen with pressure, finger does not draw in Pencil mode, text, shape, move, undo/redo, zoom/pan don’t change stored positions, reload preserves everything; whole & partial eraser; two‑finger pinch; tap‑select and lasso‑select of thin strokes.
- **PDF:** corrupt file rejected; 5‑page import with previews; sizes & 90° rotation preserved; annotations on two pages (incl. rotated); stable after zoom; internal link jumps to page 4; persists after reload; exported PDF has 5 pages, preserved sizes/rotation, and ink rendered at the drawn positions.
- **Focus:** start → pause → resume → navigate → reload → complete, using a controlled clock; exactly one session recorded with the correct duration and task link.
- **Study With Me:** invalid URL rejected, two valid formats saved, favourite, playlist add/remove, playback failure shows a message and the direct YouTube link, player persists across screens.
- **Tasks/Projects:** progress from real tasks, consistent status across views, quick add, delete needs confirmation.
- **Round 4:** dialogs keep keyboard focus while typing; sparse fast ink becomes a smooth curve; finger tap selects a shape in pen mode, style bar edits it, Pencil returns to writing; image crop keeps scale + opacity; press‑and‑hold menus (link, open link, copy/paste at point, comments); PDF word select → handle drag → copy → paste as text, highlight; copy a PDF page with ink into another notebook and export it.
- **Round 3:** hold‑to‑shape (rectangle; line snaps to its corner; a quick stroke stays ink), eraser removes shapes, Box/Lasso selection and drag‑inside‑selection to move, text font & size (new and selected text), folders (create, move in, breadcrumb), draggable Study player that keeps its position.

`src/**/*.test.ts` (Vitest): timer maths, shape recognition, task view filters, progress/goal/analytics formulas, YouTube URL parsing (accept/reject cases).

Also checked manually by screenshots: Thai text on the canvas; iPad landscape & portrait, phone, light & dark; offline reload of the production build.

## 4. Known limitations (honest list)

- **Not tested on a real iPad or Apple Pencil yet.** Tests simulate pen/touch events in Chromium. Latency, palm rejection and pressure feel must be verified on your device.
- Browser handwriting cannot match native Goodnotes latency; palm rejection is best‑effort.
- Apple Pencil double‑tap (and Pencil Pro squeeze) are not available to web apps in Safari, so pen ↔ eraser swapping by double‑tap needs a future native iPad app.
- Very large boards (thousands of strokes) pan less smoothly; ~400 strokes pans at ~60 fps in tests. No tile cache / spatial index yet.
- PDF pages are re‑rendered as whole pages (no tiling); extremely deep zoom on huge pages is capped for memory safety.
- iPad Safari lacks streamed‑text support that pdf.js needs; Orbit adds it (`src/lib/polyfills.ts`), covered by `e2e/safari-gaps.spec.ts`. Testing is still in Chromium — real Safari/WebKit isn’t run in CI here.
- PDF text selection uses the PDF’s text layer with approximate character widths, so selection edges can be a little off on some fonts; scanned PDFs have no text to select. Pasting from the system clipboard on iPad shows Safari’s own “Paste” confirmation.
- Pasted pages are added as one undo step for their ink only — to undo a page paste, remove the page.
- Shape recognition is heuristic: very rough or tiny drawings may stay as ink (just redraw and hold). Fonts like Noteworthy/Marker Felt/Didot exist on iPad/Mac; other devices fall back to a similar system font.
- Not implemented: image cropping, handwriting recognition/OCR, PDF form filling, password‑protected PDFs, cross‑device sync, collaboration.
- PDF links: internal page links and web links are supported; other link actions (named actions, JavaScript) are ignored. Standard export keeps the original page tree only when pages weren’t reordered/added/removed; otherwise links in the exported file may not survive.
- Text boxes and widgets are embedded as images in the standard export (Thai and other scripts render correctly, but are not selectable).
- iPad Safari may not play the chime or show notifications while Orbit is in the background.
- Some YouTube videos refuse embedding, are private, or are region/age‑restricted; Orbit shows a message and an “Open on YouTube” link. Titles are looked up via YouTube oEmbed when reachable; otherwise you type them.
- Local storage can be cleared by the browser under storage pressure (Orbit requests persistent storage). Keep backups.

## 5. Architecture

```
src/
  app/            App shell, routes, navigation, error boundaries
  components/     Liquid Glass components (glass/), Page layout, Picker, Markdown, BlobImage
  db/             Dexie schema (db.ts), data model (types.ts), repository helpers (repo.ts)
  canvas/         Canvas engine
    store.ts        per-editor state: objects, selection, tools, undo/redo, debounced persistence
    CanvasEditor    Konva stage, Pointer Events input engine, pan/zoom, culling, transformer
    surface.ts      "surfaces": one unbounded board, or one bounded surface per document page
    nodes.tsx       renderers for every object type (incl. live widgets)
    geometry/ink    hit-testing, partial erase, resampling, perfect-freehand outlines
    Toolbar, Inspector, Minimap, TextEditOverlay, EditorWorkspace (chrome + inserts + shortcuts)
  pdf/            pdf.js loading (Blob range transport), rendering cache, links, import, export (pdf-lib)
  features/       tasks (dialog, rows), notes, study (YouTube player, floating dock)
  pages/          one file per screen
  lib/            timer maths, metrics, YouTube parsing, backup, files, utils
  stores/         focus timer (persisted), settings/theme
e2e/            Playwright acceptance tests + fixtures
sw-plugin.ts    build step that generates the offline service worker
```

Key decisions:

- **Vite + React + TypeScript (strict)** instead of Next.js — the app is local‑first and fully client‑side, so a static build is simpler and hosts anywhere.
- **Konva** for the canvas (MIT licence; tldraw requires a commercial licence key for production).
- **One coordinate model for boards and PDFs.** Objects store coordinates local to their surface. On a PDF page that is PDF points in the page’s displayed orientation, so annotations stay aligned at any zoom, screen size or after reordering pages.
- **High‑frequency input bypasses React.** The in‑progress stroke is drawn directly on a Konva layer; React state updates only on commit. During pan/zoom React updates are throttled and Konva’s hit graph is skipped.
- **Canvas presentation is separate from business data.** A task card on a board stores only `{refId}`; moving it never changes the task. Completing it updates the task record everywhere.
- **Time tracking is derived, never accumulated twice:** actual time = linked focus‑session time + manually logged minutes.
- **Timer = absolute timestamps** (`accumulated + now − segmentStart`), so it is exact after background tabs and reloads.

### Data model (IndexedDB, schema v2)

`workspaces, boards, canvasObjects (ownerId = boardId or documentId:pageId), documents (pages with stable ids), files (original PDFs/images as Blobs), thumbs (cache), tasks, projects, goals, events, habits, habitLogs, dayPlans, focusSessions, notes, videoCategories, videos, playlists, settings, folders`. v1 → v2 migration turns old free‑text folder names into real folders. Every record has `createdAt/updatedAt` for a future sync engine.

## 6. Cloud sync (next phase — not built)

Planned approach with Supabase: mirror each table with `user_id` + row‑level security, store PDFs/images in Supabase Storage, push local changes from a queue keyed by `updatedAt`, pull remote changes on reconnect, and resolve conflicts per record (newest `updatedAt` wins; for canvas objects per object, so two devices editing different strokes merge cleanly). Until then, use backup/restore to move data between devices.

## Cloud sync (Supabase)

Orbit is local‑first: the device's IndexedDB is the source of truth and the app never waits for the network. When signed in, changes sync across devices.

**How it works** (`src/sync/`)
- Every local create/update/delete is noted in a change log (`syncOutbox`, Dexie hooks, one entry per record).
- **Push** uploads the current version of each changed record to `public.records` (files: bytes to the private `files` Storage bucket first). **Pull** downloads rows with `rev` greater than the device's cursor.
- Runs after changes (2 s debounce), on launch, when the app returns to the foreground, when the network returns, and every 30 s.
- Conflicts: last upload wins per record. A pending local change is never overwritten by a download.
- First sign‑in on a device downloads the account first, then uploads only what the device has that the account doesn't (a new device never overwrites your settings). Signing in with a *different* account on a device that has notebooks asks: add them to this account, or start empty on this device.
- Files over 50 MB (free plan limit) stay on their device; a file that can't be downloaded is skipped — neither blocks the rest.
- Signing out keeps everything on the device.

**Set up a project**
1. Create a Supabase project and run `supabase/migrations/20261021_orbit_sync.sql` (table, revision trigger, Row Level Security, private `files` bucket).
2. In Vercel → Settings → Environment Variables add `VITE_SUPABASE_URL` and `VITE_SUPABASE_PUBLISHABLE_KEY` (see `.env.example`), then redeploy.
3. Supabase → Authentication → URL Configuration: set **Site URL** to the production Vercel URL and add it to **Redirect URLs**.
4. Sign‑in methods: Email + password and email links work out of the box (the built‑in email sender is rate‑limited — add your own SMTP before launch). **Google** needs an OAuth client (Google Cloud Console) entered under Authentication → Providers. **Sign in with Apple** needs an Apple Developer account (Services ID + key).

Without the two environment variables the app runs fully on‑device and Settings → Account says sync isn't switched on.
