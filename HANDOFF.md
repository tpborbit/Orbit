# Orbit — handoff for a new Claude session

Written 2026-11-18. Read this first, then `README.md` (features, architecture, known limitations, sync setup).
Contains **no secrets**. Never ask the owner to paste keys into chat; they go into GitHub/Vercel/Supabase settings.

---

## 1. What this is

**Orbit** is an iPad-first study and planner app: infinite handwritten canvas, PDF import/annotate/export, typed notes with ink (like Apple Notes), tasks/projects/goals, planner, Pomodoro focus, "Study With Me" video library, analytics. Apple-style "Liquid Glass" UI.

- The owner runs an **education business** (SAT-prep startup; Orbit is a separate product/personal tool). Treat this as a business project.
- Stack: Vite, React 19, TypeScript (strict), Konva (canvas), Dexie/IndexedDB (local-first source of truth), Supabase (auth + sync), TipTap 3 (notes), pdf.js / pdf-lib, Zustand, Tailwind. Tests: Vitest (59 unit) + Playwright (~60 spec files, ~135 tests).
- **Local-first:** the app never waits for the network. Supabase sync is optional and runs when signed in.
- **Invite-only:** sign-in required; new accounts wait for the admin's approval (`supabase/migrations/20261022_orbit_access.sql`; request email sent through Resend).

## 2. How the owner wants you to work (their standing preferences)

- Concise, direct, professional; answer from a **business-owner view**. Facts and correctness over emotion.
- **Ask for clarification instead of assuming.** Work step by step. They must understand every part of what you build.
- **Think critically**: give other perspectives, push back when something is a bad idea, don't just agree.
- Honest about limits (e.g. "iPad Safari can't do X"). Several earlier answers were of the form "can't on iPad, here's the alternative", and the owner chose from the options.
- Typical request loop: owner asks for a feature → you ask 1–3 multiple-choice questions if scope is unclear → build → test (Playwright + Vitest) → commit → push to `main` → Vercel deploys. The owner tests on a real iPad and reports back in short messages ("Its look like lasting image rather than transition effect").
- Owner writes in English, is Thai; Thai handwriting/typing correctness matters (small head-circle letters, tone marks).

## 3. Accounts and infrastructure (owned by the owner, not by you)

| Thing | Detail |
|---|---|
| GitHub | **`tpborbit/Orbit`** since 25 Nov 2026 (moved from `PonPaul/OrbitApp`, which ran out of Actions minutes; keep it as an archive). Branch: `main` only. Repo variables: `BUILD_OFFSET`=1000 (TestFlight/Android build numbers), `MAC_RUNNER`=macos-15-intel (Apple-chip Macs were never free). iPad workflow runs only by hand (check_only = compile check). |
| Vercel | Project `orbit-app`; production domain `orbit-app-pb-e2c0.vercel.app`; every push to `main` deploys. Env vars: `VITE_SUPABASE_URL`, `VITE_SUPABASE_PUBLISHABLE_KEY` (see `.env.example`; defaults are also in `src/sync/backend.ts`). |
| Supabase | Org "PonPaul's Org"; project ref `xxpwplhjtanrtpxlfsnd` (URL `https://xxpwplhjtanrtpxlfsnd.supabase.co`). Migrations in `supabase/migrations/`. Table `public.records`, private `files` Storage bucket, Row Level Security. |
| Apple | Owner has a **paid Apple Developer account**. Bundle ID `com.ponpaul.orbit`, name "Orbit" (fallback "Orbit Planner" if taken). |
| Design canvas | Claude Artifact "Orbit — 10 new UI concepts": https://claude.ai/artifact/PvNgBq7vnVDKVwDuMssFz9 (design-only mock-ups: 10 from popular apps, 10 "Claude's picks", Liquid Glass day/night, and a Liquid Glass template on the real Orbit screens). **Not implemented in the app.** It belongs to the previous Claude account; a new account can't edit it. |

A Claude session on a different account will not have the previous account's memory, MCP connectors (Supabase, etc.) or the artifact. To work on this you need: repo access (owner adds you as a collaborator or provides a clone), and for Supabase/Vercel/Apple changes the owner must do those steps or grant access.

## 4. Repo map

```
src/app/            App shell, routing (hash routes), auth gate
src/pages/          Home, Documents (library), DocumentPage (notebook editor), Planner, Tasks, Focus, Study, Settings…
src/canvas/         Konva editor: CanvasEditor, EditorWorkspace (glue, shortcuts), Toolbar, store (Zustand), ink.ts,
                    pencil.ts (graphite grain), ItemMenus, ScreenshotDialog, PhotoPanel (iPad app photo strip)
src/features/       notes (TipTap rich editor + ink), share (PWA share target), docs, style (UI-style + font pickers)…
src/db/             Dexie schema + types (UiStyle, FontChoice, Note.html/ink …)
src/sync/           Outbox, push/pull engine, auth (Supabase)
src/native/         iPad-app bridge (no-op on the website)
src/lib/            motion.ts (transitions), fonts.ts, accent.ts (UI styles), files.ts, polyfills.ts
src/pdf/            import/export
ios/                Capacitor Xcode project (iPad only, iPadOS 16+)
native/orbit-native Local Capacitor plugin (Swift): Pencil double-tap + PhotoKit recent photos
e2e/                Playwright specs; helpers.ts has freshApp(), settled(), table()
.github/workflows/  ci.yml (typecheck, unit, build, e2e) and ios.yml (iPad compile check + TestFlight upload)
```

## 5. What was built in the last stretch (newest first)

0. **Android app (Capacitor 8), 2026-11-19** — phones + tablets; owner tests on a Samsung with S Pen. `android/`, `native/orbit-native/android` (open-with/share), `.github/workflows/android.yml` (test APK on release `android-test`; signed .aab on manual run). README §2 "Android app". Supabase (checked 2026-11-19 via the Supabase connector): only **email** sign-in is enabled; Google/Apple providers are off, so the app now hides those buttons until they're switched on. Background sync (2026-11-19): upload on leave everywhere + Android foreground service toggle (see README). Calendars phase 1 (device calendars, two-way) done 2026-11-19; phase 2 = Google/Microsoft sign-in via Supabase Edge Functions (not started). iOS: first TestFlight upload succeeded 2026-11-23 (app "Orbit: Notes & Study Planner", com.ponpaul.orbit, team MW4N426SJ7; secrets ASC_KEY_ID/ASC_ISSUER_ID/ASC_KEY_P8 set, team found automatically; the workflow registers the bundle ID itself because the owner's Apple ID (Admin) can't open the developer portal). Apple warns builds need the iOS 27 SDK from April 2027.
1. **iPad app (Capacitor 8), commit 08ebce6, 2026-11-06** — see §6.
2. **Transitions (Goodnotes-style)**: open/close notebook zoom (cover grows, library fades behind, hand-off to the editor immediately; close shrinks the page into its cover), page-change slide, screen-to-screen fade, spring popovers/menus. `src/lib/motion.ts`. First version looked like "a lasting image" (overlay held still while waiting for the editor; spring easing had a long still tail) → rewritten with ease-in-out 340 ms and no waiting. Respects Reduce Motion.
3. **Pages**: after adding a page the view goes to it; deleting a page keeps your place (was jumping to page 1); toolbar tools can be reordered by dragging a grip in the toolbar settings.
4. **Appearance**: 5 UI styles (Original, Cute, Minimal, Paper, Midnight), separate heading and body fonts, 12 deliberately distinct typefaces (lazy-loaded fontsource).
5. **Screenshot**: capture an area with lasso or box → copy / save-share / paste into page / add to a typed note.
6. **Pencil**: graphite grain with pressure shading (Goodnotes Standard Pencil look).
7. **Typed notes with ink** (TipTap): type and write anywhere, drawing boxes, checklists, tables, images; live sync of open notes across devices.
8. **Android**: PWA share target / "Open with" for PDFs and links.

Earlier: toolbar customization, palettes, stickers/GIFs, audio recording synced to ink, laser pointer, desk pets, freehand crop, invert colours, rounded corners, study player, tasks/planner, Supabase sync, invite-only access. Full table in `README.md` §3.

## 5a. Native iPad editor (beta) — in progress (Nov 24)

Owner chose **option 2: hybrid** — the document editor is native on iPad (120 fps), everything else stays web.
- **Ink engine:** `native/orbit-ink` (Swift package) is a line-for-line port of `src/canvas/ink.ts` + perfect-freehand +
  `smoothInk`/`steadyLiftOff`/`straightenStroke`. Golden tests (`Tests/OrbitInkTests/golden.json`, generated by
  `GOLDEN=1 npx vitest run src/canvas/inkGolden.gen.test.ts`) run in CI (`ink-native.yml`) — **regenerate golden.json
  whenever ink.ts/geometry.ts change.** Owner: pens must look the same; **ask before rebuilding any pen.**
- **Editor UI:** `native/orbit-native/ios/Sources/OrbitNativePlugin/Editor/` — EditorModel (objects, undo/redo,
  batched saves), PageView (CATiledLayer vector PDF, templates, CAShapeLayer ink), PencilInput (coalesced + predicted
  touches, pressure refinement), EditorViewController (tools: fountain/pen/ballpoint/brush, pencil, highlighter,
  eraser whole/partial, lasso move/delete, undo/redo, 2-/3-finger tap, Pencil double-tap, page sidebar, "Classic editor").
- **Bridge:** plugin `openEditor({config})` → events `editorSave` (JSON put/del → db.canvasObjects, so sync works)
  and `editorClosed`. JS: `src/features/nativeEditor/nativeEditor.ts`; `DocumentOpener` in DocumentPage routes
  documents there when Settings → Writing → **Native editor (beta)** is on (off by default; iPad app only).
  Test: `e2e/native-editor.spec.ts` (mock).
- **Parity work (Nov 24, owner's rule: ALL Orbit tools in native):** steps 1–7 done and compiling:
  1. text/pictures/stickers/cards/widgets/comments shown as images drawn by the web's own components
     (`features/nativeEditor/snapshots.ts`, redrawn when changed); PDF planner links + item links tappable;
  2. box/lasso select, move/resize/rotate, copy/cut/duplicate/paste, colour, group, screenshot (copy/share);
  3. native text tool (UITextView, Scribble), variants/fonts/size/colour/bold/italic/align;
  4. shapes (+hold-to-shape, Swift port `Recognize.swift` golden-tested), connectors, arrows/dashes;
  5. image / stickers / Insert cards & widgets via web pickers (`NativePicker.tsx`; native parks itself,
     `editorRequest` → `editorResume`);
  6. laser (fade/stay), hand tool, voice recording + playback (web recorder runs underneath; editor is
     `.overFullScreen`), ink fades in time;
  7. page add/duplicate/flag/move/delete + PDF search (commands → web), live sync (liveQuery → `remote`),
     finger-draw mode, toolbar order from Settings.
  Channels: JS→native `editorSnapshots({json})` with keys snaps/links/recordings/recording/playback/pages/search/remote;
  native→JS events editorSave / editorRequest / editorCommand / editorClosed. Tests: `e2e/native-editor.spec.ts`.
- **Owner's rule (24 Nov): EVERYTHING Orbit has, in every detail, rebuilt in Swift in the native editor.** Reference:
  README §3 table + the owner's request list (chat 24 Nov 14:46). Comparison PDF made 24 Nov (78 features).
  Done natively since: Orbit chrome (header pills, glass toolbar, Lucide icons via `LucideData.swift` generated by
  `scripts/gen-native-icons.mjs`, Pen / Select tap-again menus, 3 size slots + editor, palette with sets / presets /
  custom / picker / edit / remove / hold-drag, toolbar settings show/hide/reorder + Pencil & touch); finger-tap select
  in any tool, style bar, press-and-hold menus, links, comments, lock, z-order, select all on page, screenshot paste
  into page; native photo/file pickers; focus widget native; task / habit / checklist taps; native card picker.
  Done 24 Nov (later): page panel `EditorPages.swift` (Pages | Open tabs, ink thumbnails, hold-drag reorder, select
  → flag/delete/export, full-screen grid with hold-drag paint select + Select all, left-edge swipe, Open tab switches
  docs via close reason `open:<id>`); Add pages sheet (background incl. Same as this, size, orientation, where, 1–20);
  Export / Share / Print / Present (`EditorExport.swift`; files built by the web exporter through command `export`,
  Present pages rendered by `render-page`; Pencil laser 700 ms, keyboard); PDF text selection with PDFKit
  (`EditorTextSelection.swift`: hold a word, handles across pages, Look Up / Copy / Highlight / Link / Comment /
  Select All / All Pages); invert like the web (`Invert.swift`: hue-keeping PDF invert with pictures kept via
  CGPDFScanner image quads, ink `invertColor`, highlighter kept, snapshots rendered with InvertContext).
  Also done (24 Nov, evening): undoable page removal (model.pushCustom + toast), copy/paste pages between docs;
  pictures (`EditorPictures.swift`: crop rect / 7 shapes / freehand, replace, save to My stickers, GIFs play via
  CGImageSource, photo strip + Camera, native sticker panel with Orbit packs / My stickers / GIPHY); laser like the
  web (700 ms, stay 2 s); playback speed + tap ink to jump; shape corner radius; keyboard shortcuts (`EditorKeys.swift`).
  All of it compiled on 25 Nov; TestFlight build 1003 uploaded from tpborbit/Orbit.
  **Remaining:** calendar & habit & other cards drawn natively (now web-drawn pictures); opening a card (task
  dialog etc.); toolbar on side/bottom + grip; custom icons; UI styles / Cute mode / fonts; desk pets; open/close
  zoom transitions; Pen-type previews.
- CI cert clean-up: `.github/scripts/orbit_certs.py` removes only certificates made by Orbit's own builds (owner's rule).

## 6. The iPad app

**Approach:** Capacitor wraps the same web build (`dist/`) inside a native iPad app, so there is one codebase. The service worker is disabled inside the app (`src/main.tsx`). `capacitor.config.ts`: appId `com.ponpaul.orbit`, webDir `dist`.

**Native features (compiled, NOT yet run on a real device):**
- **Open in Orbit** from Files/Mail/Share: `Info.plist` document types (PDF, images) → `src/native/index.ts` routes `file://` URLs → `openSharedFile()` in `src/features/share/SharedPage.tsx` (PDF → import dialog; picture → new typed note).
- **Pencil double-tap:** Swift `UIPencilInteraction` → JS event `orbit:pencil-tap` with the iPad's own preference (`switchEraser` / `switchPrevious` / `ignore` / …) → handled in `EditorWorkspace.tsx`. Respects the owner's Settings → Apple Pencil choice.
- **Image tool = Goodnotes-style photo strip:** PhotoKit recent photos (grid of thumbnails, tap to insert) + Camera + Files, `src/canvas/PhotoPanel.tsx`. On the website the image button still opens the file picker. Permission strings in `Info.plist`.
- **Auth return:** custom URL scheme `com.ponpaul.orbit://auth`. Email links and Google/Apple OAuth (in an in-app Safari sheet, because Google blocks web-view sign-in) come back through `finishAuthRedirect()` in `src/sync/auth.ts` (PKCE `exchangeCodeForSession`).
- Icon is the favicon rendered at 1024 px; splash is a plain background with the logo. Both are placeholders to polish.

**CI:** `.github/workflows/ios.yml`
- On push touching iPad files: unsigned Release compile on `macos-15` / Xcode 26.3 → **passed** on 2026-11-06 (BUILD SUCCEEDED).
- Manual "Run workflow": archive with automatic signing via an App Store Connect API key, then upload to TestFlight. **Never run yet** because the secrets weren't added when this was written. Expect the first signed run to need fixes (provisioning/capabilities).

**Steps the owner had to do (status unknown; ask them):**
1. Create the app in App Store Connect (iPad, bundle ID `com.ponpaul.orbit`, name "Orbit").
2. Create a Team API key with **Admin** role (.p8 downloadable once).
3. Add GitHub repo secrets: `APPLE_TEAM_ID`, `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_P8` (whole file text).
4. Supabase → Authentication → URL Configuration → Redirect URLs: add `com.ponpaul.orbit://auth` (without it, in-app sign-in fails).
5. GitHub → Actions → "iPad app → TestFlight" → Run workflow; wait 10–30 min; add self as internal tester; install via TestFlight.

**First things to do next:** ask which of those steps are done; if the workflow ran, get the exact error log; on a real iPad verify (a) Pencil double-tap in each of the 3 iPad settings, (b) photo permission prompt + strip + insert, (c) "Open in Orbit" for a PDF and a JPEG, (d) email-link and Google sign-in return into the app, (e) safe areas / status bar / keyboard behaviour in the WKWebView, (f) handwriting latency vs. Safari (it should be the same or better).

**Known gaps / risks for the iPad app:**
- Sign in with Apple is **required by App Store review if Google sign-in is offered** (applies to the public App Store, not to TestFlight). Needs Apple Services ID + key in Supabase.
- Public App Store later needs: privacy policy URL, screenshots, a demo account (the app is invite-only, so reviewers need an approved account), age rating, account-deletion flow (Apple requires in-app account deletion when accounts can be created).
- `ios/App/CapApp-SPM` is generated by `npx cap sync ios`; the workflow runs sync each time. Local plugin lives in `native/orbit-native` (Swift Package).
- Shared images on Android and Liquid Glass as a real 6th style were offered but not requested.

## 7. How to run and test

```bash
npm install
npm run dev                 # http://localhost:5173
npm run typecheck && npm test
npm run build
npx playwright install chromium   # once
npm run test:e2e                  # starts its own server; the full suite takes ~15 min
npx playwright test e2e/<file>.spec.ts            # one spec
npx cap sync ios                                  # after changing web code/plugins (build first)
```

Test conventions that bit us:
- `freshApp(page, '/documents')` resets storage; `table(page, 'name')` reads IndexedDB.
- Animations: popovers/dialogs spring open, so measure or click only after `await settled(page)` (helpers.ts). Several crop/toolbar tests were flaky until this was added.
- The notebook-zoom overlay lives only ~0.5 s, so `transitions.spec.ts` samples it per frame inside the page rather than polling from Playwright.
- Dev-only test hooks: `window.__orbitPhotoMock` (fake photo library, used by `e2e/ipad-app.spec.ts`), `window.__orbit.store`.
- Known flaky specs (pass on rerun): sidebar-dock, study-player drag/`study.spec.ts`, planner-drag. The CI run on 2026-11-01 failed once on `study.spec.ts`; the 2026-11-06 run was green.
- `share-target.spec.ts` needs the production build (it runs `vite preview` on port 4179).

## 8. Decisions already made (don't re-litigate without telling the owner)

- Vite, not Next.js. Local-first storage; Supabase sync; last-write-wins per record.
- iPad app = Capacitor wrapper (not a Swift rewrite, not React Native). TestFlight first, public App Store later.
- Liquid Glass true refraction is Chromium-only; the iPad-safe version is frosted blur with an inner rim. Background photos from the Liquid Glass zip are unlicensed, so not used.
- Design concepts are Orbit's own design system, not another brand's.

## 9. Suggested backlog (propose, don't assume)

1. Finish the TestFlight pipeline and verify on a real iPad (§6).
2. Implement one of the design concepts as a selectable 6th UI style (the owner liked the Liquid Glass template; ask which).
3. Sign in with Apple + account deletion + privacy policy, before any public App Store submission.
4. Add your own SMTP for Supabase auth emails (built-in sender is rate-limited) before inviting many testers.
5. Real-iPad performance pass: large boards (thousands of strokes), PDF tiling.
