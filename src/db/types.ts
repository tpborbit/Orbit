/**
 * Orbit data model.
 *
 * Conventions
 * - Every record has a stable string `id` (nanoid) and ISO `createdAt` / `updatedAt`.
 *   `updatedAt` is what a future cloud sync will use for conflict detection.
 * - Calendar dates (no time) are stored as local `yyyy-MM-dd` strings.
 * - Instants are stored as epoch milliseconds (numbers) or ISO strings.
 * - Large binary data (PDFs, images) lives in the `files` table as Blobs,
 *   never as base64 inside ordinary records.
 */

export const SCHEMA_VERSION = 5

export interface BaseRecord {
  id: string
  createdAt: string
  updatedAt: string
}

/* ----------------------------- Workspaces ----------------------------- */

export interface Workspace extends BaseRecord {
  name: string
  color: string
}

/* ------------------------------- Boards ------------------------------- */

export type PaperColor = 'white' | 'cream' | 'dark' | 'transparent'
export type PaperPattern = 'none' | 'lined' | 'dotted' | 'grid'

export interface PaperBackground {
  color: PaperColor
  pattern: PaperPattern
}

export interface Viewport {
  x: number // stage offset in screen px
  y: number
  scale: number
}

export interface Board extends BaseRecord {
  name: string
  workspaceId?: string
  projectId?: string
  /** yyyy-MM-dd when this board is the planner canvas for a day */
  plannerDate?: string
  background: PaperBackground
  viewport: Viewport
  favorite: boolean
  /** Serialization format version of this board's objects */
  formatVersion: number
}

/* --------------------------- Canvas objects --------------------------- */

/** 'pen' is the legacy name of the fountain pen (strokes saved before pen types existed). */
export type InkTool = 'pen' | 'fountain' | 'ballpoint' | 'brush' | 'pencil' | 'highlighter'

/** Items that can appear in the canvas toolbar, in the user's chosen order. */
export type ToolbarItem =
  | 'select'
  | 'underline'
  | 'tape'
  | 'hand'
  | 'pen'
  | 'pencil'
  | 'highlighter'
  | 'eraser'
  | 'text'
  | 'shape'
  | 'connector'
  | 'laser'
  | 'record'
  | 'image'
  | 'sticker'
  | 'ruler'
  | 'insert'

export interface StrokeData {
  tool: InkTool
  color: string
  size: number
  opacity: number
  /** Flat list [x, y, pressure, x, y, pressure, ...] relative to object x/y */
  points: number[]
  /** true when pressure values come from a real stylus */
  pressure: boolean
}

export type TextVariant = 'text' | 'heading' | 'sticky' | 'callout' | 'checklist'

export interface ChecklistItem {
  id: string
  text: string
  done: boolean
}

export interface TextData {
  variant: TextVariant
  text: string
  fontSize: number
  color: string
  fill: string // background colour ('' = none)
  align: 'left' | 'center' | 'right'
  bold: boolean
  italic?: boolean
  /** font family key (see canvas/text.ts FONTS) */
  font?: FontKey
  items?: ChecklistItem[]
  underline?: boolean
  /** parts styled differently from the box: [s, e) in UTF-16 offsets of `text`, sorted, not overlapping */
  spans?: TextSpan[]
}

/** a styled part of a text box (missing = as the box) */
export interface TextSpan {
  s: number
  e: number
  b?: boolean
  i?: boolean
  u?: boolean
  /** colour (#rrggbb) */
  c?: string
  /** font size */
  z?: number
}

export type FontKey = 'sans' | 'serif' | 'rounded' | 'mono' | 'hand' | 'marker' | 'elegant' | 'sarabun' | 'times'

/** polygon: closed shape from `points` (e.g. triangles from hold-to-shape) */
export type ShapeKind = 'rect' | 'ellipse' | 'line' | 'arrow' | 'polygon' | 'tape' | 'washi'

export interface ShapeData {
  kind: ShapeKind
  stroke: string
  fill: string
  strokeWidth: number
  /** for line/arrow: flat points relative to x/y */
  points?: number[]
  /** 0–1, default 1 */
  opacity?: number
  dash?: boolean
  /** dotted line (round dots) */
  dotted?: boolean
  /** dash / dot spacing, times the usual; missing = 1 */
  dashScale?: number
  /** line: draw a smooth curve through the points (wavy and swoosh underlines) */
  curve?: boolean
  /** what the iPad's Underline tool needs to change the underline's style later (kept as it is) */
  ul?: Record<string, unknown>
  /** rectangle corner radius (canvas units); missing = 6 */
  radius?: number
  /** study tape: covering what's under it (tap to peek / cover again); missing = covering */
  revealed?: boolean
}

export interface ImageData {
  fileId: string
  naturalWidth: number
  naturalHeight: number
  /** visible part of the image, in natural pixels (undefined = whole image) */
  crop?: { x: number; y: number; width: number; height: number }
  /** freehand crop: polygon [x0,y0,x1,y1,…] in natural pixels; outside is hidden */
  clip?: number[]
  /** the clip came from a shape (heart, circle…): reopening crop shows that shape */
  clipShape?: 'rounded' | 'circle' | 'heart' | 'star' | 'flower' | 'hexagon' | 'triangle'
  /** 'rounded' crop: corner roundness, 0–0.5 of the shorter side */
  clipRound?: number
  /** 0–1, default 1 */
  opacity?: number
}

/** A comment pin on a board or page. */
export interface CommentData {
  text: string
  /** PDF text the comment was made on, if any */
  quote?: string
  color: string
}

/** Where tapping an item takes you. */
export interface ObjectLink {
  url?: string
  /** a page of the same document */
  pageId?: string
}

export interface ConnectorData {
  fromId: string
  toId: string
  color: string
  arrow: boolean
}

export interface RefData {
  /** id of the referenced record (task / project / goal / note / document) */
  refId: string
}

export interface PdfPageData {
  documentId: string
  pageId: string
}

export type CanvasObjectType =
  | 'stroke'
  | 'text'
  | 'shape'
  | 'image'
  | 'connector'
  | 'task'
  | 'project'
  | 'goal'
  | 'note'
  | 'document'
  | 'pdfPage'
  | 'calendar'
  | 'focus'
  | 'habits'
  | 'comment'

export interface CanvasObjectDataMap {
  stroke: StrokeData
  text: TextData
  shape: ShapeData
  image: ImageData
  connector: ConnectorData
  task: RefData
  project: RefData
  goal: RefData
  note: RefData
  document: RefData
  pdfPage: PdfPageData
  calendar: Record<string, never>
  focus: Record<string, never>
  habits: Record<string, never>
  comment: CommentData
}

export interface CanvasObjectBase<T extends CanvasObjectType = CanvasObjectType> {
  id: string
  /** Board id OR `${documentId}:${pageId}` for PDF / notebook page annotations */
  ownerId: string
  type: T
  x: number
  y: number
  width: number
  height: number
  rotation: number
  z: number
  groupId?: string
  locked: boolean
  link?: ObjectLink
  data: CanvasObjectDataMap[T]
  createdAt: string
  updatedAt: string
}

export type CanvasObject = {
  [K in CanvasObjectType]: CanvasObjectBase<K>
}[CanvasObjectType]

/* ------------------------- Documents & PDFs --------------------------- */

export type PageTemplate = 'blank' | 'lined' | 'dotted' | 'grid' | 'cornell'

export type PageSource =
  // 0-based index in the original PDF. `fileId` is set when the page was pasted from another
  // document's PDF; otherwise the document's own file is used.
  // `from`: a turned page is a one-page copy in a file of its own; this is the PDF page it was (for Contents).
  | { kind: 'pdf'; index: number; fileId?: string; from?: { fileId: string; index: number } }
  | { kind: 'template'; template: PageTemplate }

export interface DocPage {
  /** Stable page id; annotations are keyed by it, so reordering never loses them */
  id: string
  source: PageSource
  /** flagged by the user (listed under "Flagged pages" in the library) */
  flagged?: boolean
  /** Page size in PDF points (1/72 in), already accounting for page rotation */
  width: number
  height: number
  rotation: number
}

export interface OrbitDocument extends BaseRecord {
  title: string
  /** locked: opens only with Face ID or the lock password (iPad) */
  locked?: boolean
  /** layers above the first one (items carry data.layer; none = the first layer), bottom to top */
  layers?: DocLayer[]
  /** view the document with inverted colours (dark page, light ink); pictures keep their colours */
  invert?: boolean
  kind: 'pdf' | 'notebook'
  /** files table id of the original PDF (never modified) */
  fileId?: string
  fileName?: string
  fileSize?: number
  pages: DocPage[]
  /** ids of pages taken out of it (sync: a page missing on one device but not in here is put back) */
  gonePages?: string[]
  workspaceId?: string
  projectId?: string
  /** yyyy-MM-dd the planner is linked to */
  linkedDate?: string
  favorite: boolean
  lastPageId?: string
  paper: PaperColor
  /** Imported as a standalone planner (shown in the Planner section) */
  isPlanner: boolean
  /** @deprecated v1 free-text folder name; migrated to folderId */
  folder?: string
  folderId?: string
  /** custom cover shown in the library instead of the first page */
  cover?: IconChoice
}

/** A user-chosen icon: one of Orbit's built-in icons/emoji, or an imported image (files table). */
export type IconChoice = { kind: 'builtin'; id: string } | { kind: 'image'; fileId: string; /** cropped to a shape when imported (baked into the image) */ shape?: string }

/** Folder for documents (nestable). */
export interface DocFolder extends BaseRecord {
  name: string
  parentId?: string
  color: string
  /** custom icon shown on the folder */
  icon?: IconChoice
}

/** A sticker saved in "My stickers" (imported image/GIF, or a GIF kept from search). */
export interface Sticker extends BaseRecord {
  fileId: string
  name: string
  animated: boolean
  source: 'mine' | 'giphy'
}

/** An audio recording made while writing; ink created during it can be replayed in sync. */
export interface Recording extends BaseRecord {
  /** board id or document id it was recorded in */
  ownerKey: string
  /** audio blob in the files table */
  fileId: string
  title: string
  /** epoch ms when recording started (ink createdAt is compared against this) */
  startedAt: number
  durationMs: number
  /** what was said: lines with their time in the recording (ms), written on the iPad */
  transcript?: { t: number; text: string }[]
  transcriptState?: 'working' | 'done' | 'failed'
  transcriptLang?: string
}

export interface StoredFile {
  id: string
  name: string
  type: string
  size: number
  blob: Blob
  createdAt: string
}

/** Rendered page thumbnails (cache; safe to delete) */
export interface PageThumb {
  key: string // `${documentId}:${pageId}`
  blob: Blob
  createdAt: string
}

/* -------------------------------- Tasks ------------------------------- */

export type TaskStatus = 'todo' | 'in_progress' | 'done' | 'cancelled'
export type TaskPriority = 'none' | 'low' | 'medium' | 'high'

export interface Subtask {
  id: string
  title: string
  done: boolean
}

export interface Recurrence {
  freq: 'daily' | 'weekly' | 'monthly'
  interval: number
  /** weekly only: the weekdays it repeats on (0 = Sunday … 6 = Saturday); older versions ignore it and repeat weekly */
  days?: number[]
}

export interface Task extends BaseRecord {
  title: string
  description: string
  status: TaskStatus
  priority: TaskPriority
  dueDate?: string // yyyy-MM-dd
  dueTime?: string // HH:mm
  /** scheduled time block start (epoch ms) */
  scheduledStart?: number
  estimateMinutes?: number
  /** Manually logged minutes. Focus-session time is derived separately (never double counted). */
  manualMinutes: number
  projectId?: string
  subject?: string
  tags: string[]
  subtasks: Subtask[]
  recurrence?: Recurrence
  completedAt?: string
  /** planner page link */
  documentId?: string
  pageId?: string
  /** linked documents / pages (several allowed) */
  links?: Array<{ documentId: string; pageId?: string }>
  /** id of the recurring task this one was generated from */
  recurringFromId?: string
  /** a spaced review of a page (documentId/pageId): which review this is, 0 = the first (see REVIEW_DAYS) */
  reviewStep?: number
}

/* ------------------------- Projects & goals --------------------------- */

export type ProjectStatus = 'planning' | 'active' | 'on_hold' | 'completed' | 'archived'

export interface Milestone {
  id: string
  title: string
  dueDate?: string
  done: boolean
}

export interface Project extends BaseRecord {
  name: string
  description: string
  color: string
  icon: string
  status: ProjectStatus
  startDate?: string
  targetDate?: string
  notes: string
  milestones: Milestone[]
}

export type GoalMeasure =
  | { kind: 'projects' } // average task-completion of linked projects
  | { kind: 'numeric'; unit: string; target: number; current: number }

export interface Goal extends BaseRecord {
  title: string
  description: string
  targetDate?: string
  projectIds: string[]
  measure: GoalMeasure
  archived: boolean
}

/* ------------------------- Calendar & habits -------------------------- */

export interface CalendarEvent extends BaseRecord {
  title: string
  start: number // epoch ms
  end: number
  allDay: boolean
  /** all-day events: the calendar days (yyyy-MM-dd, endDay = the day after the last), the same in every time zone */
  startDay?: string
  endDay?: string
  /** the start and end those days were saved with: if they differ, an older Orbit moved the event since */
  daysFor?: string
  color: string
  notes: string
  location?: string
  url?: string
  /** repeats: none (unset), daily, weekdays, weekly, biweekly, monthly, yearly */
  repeat?: RepeatRule
  /** last day it repeats (yyyy-MM-dd); unset = forever */
  repeatUntil?: string
  /** reminders, minutes before the start (0 = at the time) */
  alerts?: number[]
}

export type RepeatRule = 'daily' | 'weekdays' | 'weekly' | 'biweekly' | 'monthly' | 'yearly'

export interface Habit extends BaseRecord {
  name: string
  color: string
  archived: boolean
}

export interface HabitLog {
  id: string // `${habitId}:${date}`
  habitId: string
  date: string
  createdAt: string
}

export interface DayPlan {
  date: string // primary key yyyy-MM-dd
  priorityTaskIds: string[]
  notes: string
  boardId?: string
  /** the day's native notebook (the iPad's day page / Today canvas) */
  docId?: string
  /** Study log on Today: one line per thing learned that day */
  learned?: string[]
  updatedAt: string
}

/* -------------------------------- Focus ------------------------------- */

export type FocusMode = 'focus' | 'short_break' | 'long_break'
export type FocusSessionStatus = 'completed' | 'interrupted'

export interface FocusSession {
  id: string
  mode: FocusMode
  taskId?: string
  projectId?: string
  subject?: string
  plannedMs: number
  startedAt: number
  endedAt: number
  /** Active (un-paused) time actually spent */
  elapsedMs: number
  status: FocusSessionStatus
  date: string // local yyyy-MM-dd of startedAt
  /** "I will…" intention (café mode) */
  note?: string
  /** café mode order, for fun stats */
  cafe?: { drink: string; size: string }
}

/* -------------------------------- Notes ------------------------------- */

export interface Note extends BaseRecord {
  title: string
  /** plain text after the first line (search, previews, note cards); older notes: Markdown */
  body: string
  /** the note as typed (rich text, with drawing boxes) */
  html?: string
  /** handwriting written anywhere on the note (px from the top-left of the text column) */
  ink?: StrokeData[]
  tags: string[]
  workspaceId?: string
  projectId?: string
  taskIds: string[]
  boardIds: string[]
  documentIds: string[]
  favorite: boolean
}

/* ---------------------------- Study With Me --------------------------- */

export interface VideoCategory {
  id: string
  name: string
  builtin: boolean
  createdAt: string
}

export interface StudyVideo extends BaseRecord {
  videoId: string // validated 11-char YouTube id
  url: string // canonical watch URL
  title: string
  channel: string
  description: string
  categoryId?: string
  favorite: boolean
  sample: boolean
  /** Duration in seconds, only when reliably known */
  durationSec?: number
}

export interface Playlist extends BaseRecord {
  name: string
  videoIds: string[] // StudyVideo.id, ordered
  favorite: boolean
}

/* ------------------------------ Settings ------------------------------ */

export type ThemePref = 'light' | 'dark' | 'system'
export type AccentName = 'blue' | 'pink' | 'lavender' | 'mint' | 'peach' | 'teal' | 'graphite'
export type CuteAccentName = 'pink' | 'lilac' | 'mint' | 'peach' | 'sky' | 'lemon'
export type InputMode = 'pencil-only' | 'finger-draw' | 'pencil-write-finger-nav'

export interface FocusPrefs {
  focusMin: number
  shortBreakMin: number
  longBreakMin: number
  sessionsBeforeLong: number
  autoStartNext: boolean
  /** a break starts by itself when a focus session ends (missing = on) */
  autoStartBreak?: boolean
  sound: boolean
  notifications: boolean
  /** the screen stays on while a focus session runs (missing = on) */
  keepAwake?: boolean
  preset: '25/5' | '50/10' | 'custom'
}

export type PhoneUiSize = 'small' | 'medium' | 'large'

/** App fonts (headings / everything else); 'default' = the style's own font */
export type FontChoice = 'default' | 'system' | 'kanit' | 'sarabun' | 'mitr' | 'chakra' | 'trirong' | 'pridi' | 'itim' | 'mali' | 'charm' | 'pattaya' | 'mono'

/** App looks: Original (frosted glass), Cute, Minimal, Paper (editorial), Midnight */
export type UiStyle = 'original' | 'cute' | 'minimal' | 'paper' | 'midnight'

/** Paper theme colours (from the 2027 planners) */
export type PaperPalette = 'muted' | 'sage' | 'blush' | 'ocean' | 'pink'

/** how a deck is studied; only what differs from normal is kept */
export interface CardStudyOptions {
  order?: 'random' | 'deck'
  /** cards each time (missing = all) */
  count?: number
  /** which side is shown first (missing = the question) */
  show?: 'back' | 'mixed'
  /** missing = due now */
  which?: 'all' | 'hard'
}

export interface Settings {
  id: 'settings'
  theme: ThemePref
  inputMode: InputMode
  pressure: boolean
  defaultPaper: PaperBackground
  snapToGrid: boolean
  reduceMotion: boolean
  reduceTransparency: boolean
  focus: FocusPrefs
  /** Canvas toolbar: which tools are shown, in order */
  toolbar: ToolbarItem[]
  /** GIPHY API key for GIF search (the user's own free key) */
  giphyKey?: string
  /** toolbar items the user has already been offered (so newly added tools appear once) */
  toolbarSeen?: ToolbarItem[]
  /** App accent colour */
  accent: AccentName
  /** Cute mode: rounder icons, rounded font, pill buttons, pastel accent (kept in step with uiStyle 'cute') */
  cute?: boolean
  /** the app's look (Settings → Appearance → Style); missing = from `cute` */
  uiStyle?: UiStyle
  /** font for titles and headings */
  headingFont?: FontChoice
  /** font for everything else (text, buttons, menus) */
  bodyFont?: FontChoice
  /** sidebar menu order (route paths); missing = default order */
  navOrder?: string[]
  /** size of the editor's top bar + toolbar on phones (narrow or short screens) */
  phoneUiSize?: PhoneUiSize
  cuteAccent?: CuteAccentName
  /** Paper theme colours; missing = the original warm paper */
  paperPalette?: PaperPalette
  /** desk pets (shown in every theme) */
  pets?: string[]
  /** replaced app icons: "nav:/tasks", "tool:pen" … */
  customIcons?: Record<string, IconChoice>
  /** flashcards: new cards a day for a deck, by its name (0 = all of them at once); missing = Orbit's own pace */
  newCardsPerDay?: Record<string, number>
  /** flashcards: a deck's study options (iPad), by its name ('*' = Today's cards of all decks); missing = normal */
  cardStudy?: Record<string, CardStudyOptions>
  seeded: boolean
}

/** A local change waiting to be uploaded (cloud sync). `k` = `${table}:${key}`. */
export interface SyncOutboxEntry {
  k: string
  table: string
  key: string
  op: 'put' | 'delete'
  /** increasing local stamp; an entry is cleared after upload only if it wasn't changed meanwhile */
  at: number
  /** when it was noted (ISO) */
  when?: string
  /** its notebook was removed from the bin: elsewhere this goes only if the notebook isn't there either */
  purged?: boolean
}

/* ------------------------------ Recycle Bin ------------------------------ */

/** Something deleted, kept for 30 days (synced, so every device shows the same bin).
 * Only the item's own record is moved here; its ink and pages stay where they are, unreachable,
 * until the item is restored or removed for good. */
export interface TrashItem extends BaseRecord {
  kind: 'document' | 'folder' | 'note' | 'board' | 'recording' | 'handwriting'
  /** id of the deleted item */
  itemId: string
  /** shown in the bin */
  name: string
  deletedAt: string
  /** the deleted records, put back as they were on restore */
  payload: {
    document?: OrbitDocument
    note?: Note
    board?: Board
    /** a voice recording (its audio stays in the files table until removed for good) */
    recording?: Recording
    /** a handwriting from Settings › My handwriting (its letters) */
    handwriting?: import('../features/handwriting/types').Handwriting
    /** a folder with everything inside it (sub-folders and their documents) */
    folders?: DocFolder[]
    documents?: OrbitDocument[]
  }
}

/** a saved version of a notebook (Version history, kept on this iPad only) */
export interface DocVersion {
  id: string
  docId: string
  /** when it was saved (ms) */
  at: number
  title: string
  pages: number
  /** items changed since the version before */
  changed: number
  /** the notebook record and its items, as gzip'd JSON */
  blob: Blob
  gz: boolean
}

/** a layer of a notebook (Layers panel) */
export interface DocLayer {
  id: string
  name: string
  hidden?: boolean
  locked?: boolean
}

/** a flashcard: a question (front) and its answer (back) in a deck, with its spaced-review schedule */
export interface Flashcard extends BaseRecord {
  deck: string
  front: string
  back: string
  /** next review (yyyy-MM-dd); due when it's today or before */
  due: string
  /** days between the last review and the next */
  interval: number
  /** how fast the interval grows (2.5 to start, 1.3 at the least) */
  ease: number
  /** reviews in a row remembered */
  reps: number
  /** times forgotten after it was learnt */
  lapses: number
  /** the notebook it was made from, if any, and the page in it ("Where is this from?") */
  documentId?: string
  pageId?: string
  /** the day it was last studied (yyyy-MM-dd) */
  reviewedOn?: string
  /** the day it was studied for the first time (yyyy-MM-dd): what counts against the day's share of new cards */
  startedOn?: string
  /** pictures on the question / answer side (db.files ids), e.g. from an Anki deck */
  frontImages?: string[]
  backImages?: string[]
  /** sound clips (db.files ids) played with the answer */
  audio?: string[]
  /** where it came from: 'anki' (imported), 'text', 'highlights', 'typed', 'picture' (circled in a notebook) */
  source?: string
  /** labels covered on the question's picture: every box, and which one this card asks for */
  cover?: CardCover
}

/** boxes over a card's picture, as parts of its width and height (0…1): [x, y, width, height] */
export interface CardCover {
  boxes: Array<[number, number, number, number]>
  /** the box this card asks for */
  at: number
}
