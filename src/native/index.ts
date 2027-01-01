/* The iPad and Android apps (made with Capacitor). Everything here is a no-op on the website, so
 * the same code runs everywhere.
 *  - "Open in Orbit" / "Open with" and the Share menu (PDFs → import, pictures → a new note,
 *    shared links/text on Android → the Shared screen)
 *  - sign-in links come back into the app (orbit's own URL scheme)
 *  - iPad: Apple Pencil double-tap → window event 'orbit:pencil-tap' (the editor switches tools)
 *  - iPad: recent photos for the image tool (Android uses the system photo picker instead) */
import { Capacitor, registerPlugin, type PluginListenerHandle } from '@capacitor/core'

export const isNativeApp = Capacitor.isNativePlatform()
export const isIosApp = isNativeApp && Capacitor.getPlatform() === 'ios'
export const isAndroidApp = isNativeApp && Capacitor.getPlatform() === 'android'
/** Orbit's website: pages the apps must load from a real https address (e.g. the YouTube player) */
export const WEB_ORIGIN = ((import.meta.env.VITE_WEB_ORIGIN as string | undefined) || 'https://orbit-app-pb-e2c0.vercel.app').replace(/\/$/, '')

/** the app's own URL scheme: sign-in links and OAuth come back here */
export const APP_SCHEME = 'com.ponpaul.orbit'
export const AUTH_CALLBACK = `${APP_SCHEME}://auth`

export type PencilAction = 'ignore' | 'switchEraser' | 'switchPrevious' | 'showColorPalette' | 'other'
export type PhotoStatus = 'granted' | 'limited' | 'denied' | 'prompt'
export interface RecentPhoto {
  id: string
  thumb: string
  width: number
  height: number
}

export interface DeviceCalendar {
  id: string
  title: string
  color: string
  account: string
  writable: boolean
}
export interface DeviceEvent {
  id: string
  calendarId: string
  title: string
  start: number
  end: number
  allDay: boolean
  /** all-day events: local dates (end is the day after the last day) */
  startDay?: string
  endDay?: string
  notes: string
  recurring: boolean
  writable: boolean
  location?: string
  url?: string
  repeat?: string
  repeatUntil?: string
  alerts?: number[]
}
export interface DeviceEventInput {
  id?: string
  calendarId: string
  title: string
  notes: string
  allDay: boolean
  start: number
  end: number
  startDay?: string
  endDay?: string
  location?: string
  url?: string
  repeat?: string
  repeatUntil?: string
  alerts?: number[]
  /** a repeating event: the start of the repeat being changed (this one and later ones change) */
  occurrence?: number
}

export interface DevicePrefs {
  scratch: boolean
  pencilPressure: 'soft' | 'normal' | 'firm'
  /** around the pages; '' = the theme's */
  deskLight: string
  deskDark: string
}

interface OrbitNativePlugin {
  photoAccess(o: { ask?: boolean }): Promise<{ status: PhotoStatus }>
  recentPhotos(o: { limit?: number; size?: number }): Promise<{ status: PhotoStatus; photos: RecentPhoto[] }>
  photo(o: { id: string; maxSize?: number }): Promise<{ path: string; name: string }>
  pencilAction(): Promise<{ action: PencilAction }>
  /** Android: the screen stays on (a focus session) */
  /** `on`: what the Android window says afterwards */
  keepAwake(o: { on: boolean }): Promise<void | { on?: boolean }>
  /** Android: ask to show notifications */
  notifyPermission(): Promise<{ granted: boolean }>
  /** Android: a notification at `at` (ms), also with Samut closed; `at` 0 takes it back */
  focusAlarm(o: { at: number; title: string; body: string; sound: boolean }): Promise<void>
  /** Android: the study reminders of the next days (none: taken back) */
  studyReminder(o: { items: Array<{ at: number; title: string; body: string }> }): Promise<void>
  /** iPad: ask for ~30 s to finish work after leaving the app (no-op on Android) */
  beginBackground(): Promise<{ id: number }>
  /** iPad: Orbit's own copy of a file another app handed over (waits for it to download; shows why if it can't) */
  stageOpened(o: { url: string }): Promise<{ path: string; name: string }>
  endBackground(o: { id: number }): Promise<void>
  /** Android: keep the app running (with an "Orbit is syncing" notification) while it's off screen */
  backgroundSync(o: { on: boolean }): Promise<void>
  /** the calendars set up on this device (see features/calendar/device.ts) */
  calendarAccess(o: { ask?: boolean }): Promise<{ status: PhotoStatus }>
  calendars(): Promise<{ calendars: DeviceCalendar[] }>
  calendarEvents(o: { from: number; to: number; calendarIds?: string[] }): Promise<{ events: DeviceEvent[] }>
  saveCalendarEvent(o: DeviceEventInput): Promise<{ id: string }>
  /** backup folders the person turned on (iCloud Drive, Google Drive, OneDrive, any folder in Files) */
  backupTargets(): Promise<{ on: boolean; targets: string[]; last: number; /** Android: the folder picked, and how many older copies stay */ folder?: string; keep?: number }>
  /** Android: pick the backup folder (turns it on) */
  backupPick(): Promise<{ ok: boolean }>
  backupSet(o: { on?: boolean; keep?: number }): Promise<void>
  /** Android: settings the native notebook reads (Settings › S Pen & touch, Paper & page) */
  /** Android Home screen widgets: what they show, what was pressed on them, and a tap that leads somewhere */
  widgetsData(o: { json: string }): Promise<void>
  widgetActions(): Promise<{ json: string }>
  widgetDone(o: { ids: string[] }): Promise<void>
  addListener(e: 'widgetOpen', cb: (d: { place: string; id?: string }) => void): Promise<PluginListenerHandle>
  addListener(e: 'widgetPressed', cb: () => void): Promise<PluginListenerHandle>
  devicePrefs(o: { set?: Partial<DevicePrefs> }): Promise<DevicePrefs>
  /** Android: crash reports (Settings › Privacy & data) */
  crashInfo(o: { auto?: boolean }): Promise<{ auto: boolean; sent: string; last: string; stopped?: boolean }>
  /** a locked notebook: Face ID or the lock password (true once unlocked, until Orbit goes to the background) */
  notebookUnlock(o: { id: string; title: string }): Promise<{ ok: boolean; reason?: string }>
  /** speech to text on the iPad (on-device when the language allows): lines with their times */
  transcribe(o: { data: string; type: string; lang: string }): Promise<{ lines: { t: number; text: string }[]; lang: string }>
  /** one notebook's Orbit file (base64) into every backup folder that's on */
  backupWrite(o: { name: string; data: string; only?: string[] }): Promise<{ written: number; missed?: string[] }>
  deleteCalendarEvent(o: { id: string }): Promise<void>
  /** iPad: Word / PowerPoint (.doc .docx .ppt .pptx) → PDF with iPadOS's Office viewer */
  officeToPdf(o: { data: string; name: string }): Promise<{ data: string }>
  /** iPad: a password-protected PDF → the same pages without the lock (wrong password: rejects "wrong-password") */
  /** Android: fingerprint, face or screen lock; ok false when cancelled or there's none */
  /** Android: the share sheet for a file, sent in base64 pieces */
  shareFile(o: { name: string; data: string; first: boolean; last: boolean }): Promise<void>
  deviceUnlock(o: { title: string }): Promise<{ ok: boolean }>
  /** Android: the reminders still to come (JSON of [{id, at, title, body, path}]); `ask` for the permission */
  setReminders(o: { json: string; ask: boolean }): Promise<{ allowed: boolean }>
  unlockPdf(o: { data: string; password: string }): Promise<{ data: string }>
  /** the same, asking for the password on the iPad's own screen, over whatever is open; '' = cancelled */
  unlockPdfAsk(o: { data: string; name: string }): Promise<{ data: string }>
  /** iPad: a web page (e.g. a GoodNotes share link) in Orbit's own browser; resolves with the file downloaded there
   * (data '' when closed without one) */
  openWebImport(o: { url: string }): Promise<{ data: string; name: string; mime: string }>
  /** iPad: where the library's notebook cards are, for the iPad's own drag and drop */
  setDragTargets(o: { items: Array<{ id: string; title: string; x: number; y: number; w: number; h: number }> }): Promise<void>
  /** iPad: this document in a new Orbit window (side by side) */
  openWindow(o: { docId: string }): Promise<void>
  /** a window's web app starting: the document it was opened for ('' = none) */
  windowStart(): Promise<{ docId: string }>
  /** fast PDF pages (see pdf/nativePdf.ts) */
  pdfStatus(o: { fileId: string }): Promise<{ size: number }>
  trail(o: { step: string }): Promise<void>
  syncCopy(o: { slot: string; path: string; fileId: string; pdf: boolean; toFolder: boolean }): Promise<{ ok: boolean; path?: string; pending?: boolean }>
  pdfWrite(o: { fileId: string; data: string; first: boolean; last: boolean; kind?: 'picture' }): Promise<void>
  pdfRender(o: { fileId: string; index: number; scale: number }): Promise<{ path: string; width: number; height: number }>
  /** iPad: the native document editor (see features/nativeEditor) */
  openEditor(o: { config: string }): Promise<void>
  /** images of items the native editor doesn't draw yet: { [id]: { png, x, y, w, h, updatedAt } } */
  editorSnapshots(o: { json: string }): Promise<void>
  /** iPad: the native editor's saves never confirmed (JSON array of { seq, at, save }) */
  editorJournal(): Promise<{ json: string }>
  /** iPad: this native editor save is stored */
  editorJournalAck(o: { seq: number }): Promise<void>
  /** notebooks kept ready in this window (a quick swap back) */
  editorWarm(): Promise<{ ids: string[] }>
  /** load a notebook ahead, not shown */
  editorPrewarm(o: { config: string }): Promise<void>
  /** the native editor is back after a web picker, with the new items: { objects } */
  editorResume(o: { json: string }): Promise<void>
  /** iPad: the native shell (sidebar, Notebooks, Settings): the whole state as JSON (see features/nativeShell) */
  shellStart(o: { json: string }): Promise<{ owner?: boolean } | void>
  /** `ok: false`: the iPad couldn't take the changes in, so it needs the whole state */
  shellState(o: { json: string }): Promise<{ ok?: boolean } | void>
  /** sync folders (iCloud Drive, Google Drive, OneDrive, any folder): see features/sync/folderSync.ts */
  syncSlots(): Promise<{ slots: Array<{ id: string; name: string; folder: string; on: boolean }>; on: string[]; wanted?: string[] }>
  syncRead(o: { slot: string; path: string; binary?: boolean }): Promise<{ exists: boolean; pending?: boolean; text?: string; b64?: string; modified?: number; error?: string; /** other versions iCloud kept of it, and the number of this read */ others?: string[]; at?: number }>
  /** `settled`: the other versions of that read (`at`) are in this one */
  syncWrite(o: { slot: string; path: string; text?: string; b64?: string; settled?: number }): Promise<{ ok: boolean }>
  /** when files in the folder last changed (ms; 0: not there), and iCloud is asked to bring them */
  syncStat(o: { slot: string; paths: string[] }): Promise<{ at: Record<string, number> }>
  syncList(o: { slot: string; dir?: string }): Promise<{ names: string[] }>
  syncSet(o: { slot: string; on: boolean; /** iCloud: Samut's own place there from now on, not the folder picked before */ home?: boolean }): Promise<{ on: boolean }>
  /** has the cloud's own app said the storage is full? (iCloud Drive) */
  syncHealth(o: { slot: string }): Promise<{ full: boolean; uploading?: number }>
  /** iPad windows: tell the other Orbit windows what changed ({ tables }) */
  windowsBroadcast(o: { json: string }): Promise<void>
  addListener(e: 'windowsMessage', cb: (d: { json: string }) => void): Promise<PluginListenerHandle>
  /** the native start / sign-in screens: { kind: boot | signin | recovery | waiting | denied | choose | error | none, … } */
  gate(o: { json: string }): Promise<void>
  /** iPad and iPhone: signing in without leaving the app (OrbitNativePlugin+SignIn.swift) */
  signInWays(): Promise<{ apple: boolean }>
  appleSignIn(): Promise<{ token: string; nonce: string; name: string }>
  webSignIn(o: { url: string; scheme: string }): Promise<{ url: string }>
  /** a button on those screens: { action, email?, password? } */
  addListener(e: 'gateAction', cb: (d: { json: string }) => void): Promise<PluginListenerHandle>
  /** answers to the shell: a file to share ({ kind: 'file', name, data }) or a PDF ready ({ kind: 'fileReady', fileId }) */
  shellReply(o: { json: string }): Promise<void>
  addListener(e: 'shellCommand', cb: (d: { json: string }) => void): Promise<PluginListenerHandle>
  /** desk pets for the whole app (native): { pets: [{ kind, species, speed, w, h, sets }] } */
  petsSet(o: { json: string }): Promise<void>
  petsCheer(o: { kind: string }): Promise<void>
  /** simulator self-test (CI): { on } when launched with ORBIT_SELFTEST=1 */
  selfTest(): Promise<{ on: boolean }>
  /** Study With Me for the whole iPad app (native): { study: {...} | null } */
  studySet(o: { json: string }): Promise<void>
  /** the native player's buttons: { action: video-next | video-prev | video-close | video-collapse | video-size, size? } */
  addListener(e: 'studyCommand', cb: (d: { json: string }) => void): Promise<PluginListenerHandle>
  addListener(e: 'docDropped', cb: (d: { id: string; x: number; y: number }) => void): Promise<PluginListenerHandle>
  addListener(e: 'editorSave', cb: (d: { json: string; seq?: number }) => void): Promise<PluginListenerHandle>
  /** the native editor wants a web picker: { kind, ownerId, x, y, pageWidth } */
  addListener(e: 'editorRequest', cb: (d: { json: string }) => void): Promise<PluginListenerHandle>
  /** the native editor's recording / playback buttons: { cmd: record-start | record-stop | recordings | play | pause | seek | stop-playback } */
  addListener(e: 'editorCommand', cb: (d: { json: string }) => void): Promise<PluginListenerHandle>
  addListener(e: 'editorClosed', cb: (d: { reason: string; pageId?: string; tools?: Record<string, unknown> }) => void): Promise<PluginListenerHandle>
  addListener(e: 'pencilDoubleTap', cb: (d: { action: PencilAction }) => void): Promise<PluginListenerHandle>
  /** Android: a file opened with / shared to Orbit, already copied into the app's cache */
  addListener(e: 'openFile', cb: (d: { path?: string; name?: string; type?: string; error?: string }) => void): Promise<PluginListenerHandle>
  /** Android: a link or text shared to Orbit */
  addListener(e: 'openText', cb: (d: { title: string; text: string }) => void): Promise<PluginListenerHandle>
  /** Android: a reminder was tapped */
  addListener(e: 'openPath', cb: (d: { path: string }) => void): Promise<PluginListenerHandle>
}

export const OrbitNative = registerPlugin<OrbitNativePlugin>('OrbitNative')

/** test hook (development builds only): pretend to be the iPad app's photo library */
interface PhotoMock {
  status: PhotoStatus
  photos: (RecentPhoto & { file: File })[]
}
const photoMock = (): PhotoMock | null => (import.meta.env.DEV ? ((window as unknown as { __orbitPhotoMock?: PhotoMock }).__orbitPhotoMock ?? null) : null)

/** the image tool opens the recent-photos panel (iPad app) instead of the file picker */
export const photoPanelAvailable = () => isIosApp || !!photoMock()

/** recent photos (asks for permission the first time) */
export async function recentPhotos(limit = 60): Promise<{ status: PhotoStatus; photos: RecentPhoto[] }> {
  const mock = photoMock()
  if (mock) return { status: mock.status, photos: mock.photos.slice(0, limit) }
  if (!isNativeApp) return { status: 'denied', photos: [] }
  let { status } = await OrbitNative.photoAccess({ ask: true })
  if (status === 'prompt') status = (await OrbitNative.photoAccess({})).status
  if (status !== 'granted' && status !== 'limited') return { status, photos: [] }
  return OrbitNative.recentPhotos({ limit, size: 240 })
}

/** one photo from the library as a File, ready for storeImage */
export async function photoFile(id: string): Promise<File> {
  const mock = photoMock()?.photos.find((p) => p.id === id)
  if (mock) return mock.file
  const { path, name } = await OrbitNative.photo({ id })
  const blob = await (await fetch(path)).blob()
  return new File([blob], name, { type: 'image/jpeg' })
}

/** the address a file on the iPad is read at. A plain path is encoded: in a name with # ? or % the rest was cut off,
 *  so "Lecture #3.pdf" could never be imported (a file:// address is encoded already) */
export const fileAddress = (path: string) => Capacitor.convertFileSrc(path.startsWith('/') ? path.split('/').map(encodeURIComponent).join('/') : path)

/** a file on the iPad, read whole; a read that fails or comes back empty is tried twice more */
export async function readNativeFile(path: string): Promise<Blob> {
  for (let tries = 0; ; tries++) {
    try {
      const r = await fetch(fileAddress(path))
      const blob = r.ok ? await r.blob() : null
      if (blob?.size) return blob
    } catch {
      /* again below */
    }
    if (tries >= 2) throw new Error('the file couldn’t be read. Please try again')
    await new Promise((r) => setTimeout(r, 400 * (tries + 1)))
  }
}

/** a name out of an address (a plain name with a % in it, "50% dextrose.pdf", stays as it is) */
export function plainName(s: string): string {
  try {
    return decodeURIComponent(s)
  } catch {
    return s
  }
}

/** a file another app handed to Orbit (file:// in the iPad app's Inbox, or Android's cache copy) */
async function openedFile(url: string, givenName?: string, givenType?: string): Promise<File> {
  const name = givenName || plainName(url.split('/').pop() || 'File')
  const blob = await readNativeFile(url)
  const type = /\.pdf$/i.test(name) ? 'application/pdf' : givenType || blob.type || guessImageType(name)
  return new File([blob], name, { type })
}

/** Android: shared links/text go to the Shared screen the same way the website's share target does */
async function openSharedText(title: string, text: string) {
  const box = await caches.open('orbit-share')
  await box.put('./__share/meta', new Response(JSON.stringify({ title, text, url: '', files: 0 }), { headers: { 'content-type': 'application/json' } }))
  location.hash = '#/shared'
}

function guessImageType(name: string): string {
  const ext = name.split('.').pop()?.toLowerCase() ?? ''
  const map: Record<string, string> = { jpg: 'image/jpeg', jpeg: 'image/jpeg', png: 'image/png', gif: 'image/gif', webp: 'image/webp', heic: 'image/heic', heif: 'image/heif' }
  return map[ext] ?? ''
}

type OpenHandler = (f: File) => void
let onOpenFile: OpenHandler | null = null
/** the app shell decides what an opened file becomes (set once, at start) */
const waiting: File[] = []
export function handleOpenedFiles(h: OpenHandler) {
  onOpenFile = h
  for (const f of waiting.splice(0)) h(f)
}

export interface WidgetPlace {
  place: string
  id: string
}
/** com.ponpaul.orbit://open/<place>?id=… (Widgets/WidgetLook.swift OWLink), else null */
export function widgetPlace(url: string): WidgetPlace | null {
  const m = url.startsWith(`${APP_SCHEME}://`) ? /^open\/([a-z]+)(?:\?id=([^&#]*))?$/.exec(url.slice(APP_SCHEME.length + 3)) : null
  return m ? { place: m[1], id: plainName(m[2] ?? '') } : null
}
let onWidgetOpen: ((w: WidgetPlace) => void) | null = null
let widgetWaiting: WidgetPlace | null = null
/** the native layout is ready to go where a widget points (null: it's gone) */
export function handleWidgetOpen(h: ((w: WidgetPlace) => void) | null) {
  onWidgetOpen = h
  if (h && widgetWaiting) {
    const w = widgetWaiting
    widgetWaiting = null
    h(w)
  }
}

let started = false
/** call once at start (does nothing on the website) */
export async function initNative() {
  if (!isNativeApp || started) return
  started = true
  document.documentElement.classList.add('native-app')
  const { App } = await import('@capacitor/app')
  // a file opened at start arrives twice (the launch address and the held "opened" event): take it once
  const seen = new Map<string, number>()
  const route = async (url: string) => {
    const now = Date.now()
    // a tap on a Home Screen widget (it may be tapped again soon; at start the address arrives twice)
    const w = widgetPlace(url)
    if (w) {
      if (now - (seen.get(url) ?? 0) < 1500) return
      seen.set(url, now)
      if (onWidgetOpen) onWidgetOpen(w)
      else widgetWaiting = w
      return
    }
    if (now - (seen.get(url) ?? 0) < 8000) return
    seen.set(url, now)
    // Android "Open with": the OrbitNative plugin copies the file and sends 'openFile' instead
    if (url.startsWith('content:')) return
    if (url.startsWith('file:')) {
      // it didn't come in: opening the same file again tries again at once (it was ignored for 8 seconds)
      const failed = () => seen.delete(url)
      try {
        // iPad: copy it in first (natively, waiting for the download); the copy is what Orbit reads
        let f: File
        if (isIosApp) {
          let staged: { path: string; name: string } | null = null
          try {
            staged = await OrbitNative.stageOpened({ url })
          } catch {
            failed()
            return // the iPad already said why
          }
          f = await openedFile(staged.path, staged.name)
        } else {
          f = await openedFile(url)
        }
        // the app may still be starting: hand it over once it's ready
        if (onOpenFile) onOpenFile(f)
        else waiting.push(f)
      } catch {
        failed()
        window.dispatchEvent(new CustomEvent('orbit:open-failed'))
      }
      return
    }
    if (url.startsWith(APP_SCHEME + ':')) {
      try {
        const { finishAuthRedirect } = await import('../sync/auth')
        await finishAuthRedirect(url)
      } catch (e) {
        window.dispatchEvent(new CustomEvent('orbit:open-failed', { detail: e instanceof Error ? e.message : 'Sign-in didn’t finish. Please try again.' }))
      }
    }
  }
  void App.addListener('appUrlOpen', (e) => void route(e.url))
  const launch = await App.getLaunchUrl().catch(() => undefined)
  if (launch?.url) void route(launch.url)
  if (isIosApp) {
    // a window opened for a document ("Open in New Window"): show it
    void OrbitNative.windowStart()
      .then((r) => {
        if (r?.docId) location.hash = `#/doc/${r.docId}`
      })
      .catch(() => {})
    void OrbitNative.addListener('pencilDoubleTap', (d) => {
      window.dispatchEvent(new CustomEvent('orbit:pencil-tap', { detail: d.action }))
    })
  }
  if (isAndroidApp) {
    void OrbitNative.addListener('openFile', async (d) => {
      try {
        if (!d.path) throw new Error(d.error || 'Couldn’t open that file.')
        onOpenFile?.(await openedFile(d.path, d.name, d.type))
      } catch (e) {
        window.dispatchEvent(new CustomEvent('orbit:open-failed', { detail: e instanceof Error ? e.message : undefined }))
      }
    })
    void OrbitNative.addListener('openText', (d) => void openSharedText(d.title, d.text))
  }
}

/** run `work` when the person leaves the app; the iPad app asks iPadOS for time to finish it */
export async function finishInBackground(work: () => Promise<void>) {
  let id: number | null = null
  if (isIosApp) id = (await OrbitNative.beginBackground().catch(() => null))?.id ?? null
  try {
    await work()
  } finally {
    if (id !== null && id >= 0) void OrbitNative.endBackground({ id }).catch(() => {})
  }
}

const BG_KEY = 'orbit-background-sync'
/** Android: "Keep syncing in the background" (per device; on unless switched off) */
export function backgroundSyncPreferred(): boolean {
  try {
    return localStorage.getItem(BG_KEY) !== '0'
  } catch {
    return true
  }
}
export function setBackgroundSyncPreferred(on: boolean) {
  try {
    localStorage.setItem(BG_KEY, on ? '1' : '0')
  } catch {
    /* ignore */
  }
}
/** tell the Android app whether to keep running for sync while off screen */
export function keepSyncingInBackground(on: boolean) {
  if (isAndroidApp) void OrbitNative.backgroundSync({ on }).catch(() => {})
}

/** open a web page in an in-app browser sheet (used for Google / Apple sign-in) */
export async function openInAppBrowser(url: string) {
  const { Browser } = await import('@capacitor/browser')
  await Browser.open({ url, presentationStyle: 'popover' })
}

export async function closeInAppBrowser() {
  const { Browser } = await import('@capacitor/browser')
  await Browser.close().catch(() => {})
}

/** iPad: open a document in a new Orbit window, next to this one */
export async function openInNewWindow(docId: string) {
  await OrbitNative.openWindow({ docId })
}

/** a step for the "Orbit closed unexpectedly" report (iPad app only; never fails) */
export function trail(step: string) {
  if (isIosApp) void OrbitNative.trail({ step }).catch(() => {})
}
