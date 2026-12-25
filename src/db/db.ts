import { watchPages } from './pagesMerge'
import type { Handwriting } from '../features/handwriting/types'
import Dexie, { type EntityTable } from 'dexie'
import type {
  SyncOutboxEntry,
  Board,
  DocFolder,
  Recording,
  Sticker,
  CalendarEvent,
  CanvasObject,
  DayPlan,
  FocusSession,
  Goal,
  Habit,
  HabitLog,
  Note,
  OrbitDocument,
  PageThumb,
  Playlist,
  Project,
  Settings,
  StoredFile,
  StudyVideo,
  Task,
  TrashItem,
  DocVersion,
  Flashcard,
  VideoCategory,
  Workspace,
} from './types'

/**
 * Local-first database (IndexedDB via Dexie).
 * Bump the version and add an `.upgrade()` when the schema changes;
 * never edit a previously shipped version block.
 */
export class OrbitDB extends Dexie {
  workspaces!: EntityTable<Workspace, 'id'>
  boards!: EntityTable<Board, 'id'>
  canvasObjects!: EntityTable<CanvasObject, 'id'>
  documents!: EntityTable<OrbitDocument, 'id'>
  files!: EntityTable<StoredFile, 'id'>
  thumbs!: EntityTable<PageThumb, 'key'>
  tasks!: EntityTable<Task, 'id'>
  projects!: EntityTable<Project, 'id'>
  goals!: EntityTable<Goal, 'id'>
  events!: EntityTable<CalendarEvent, 'id'>
  habits!: EntityTable<Habit, 'id'>
  habitLogs!: EntityTable<HabitLog, 'id'>
  dayPlans!: EntityTable<DayPlan, 'date'>
  focusSessions!: EntityTable<FocusSession, 'id'>
  notes!: EntityTable<Note, 'id'>
  videoCategories!: EntityTable<VideoCategory, 'id'>
  videos!: EntityTable<StudyVideo, 'id'>
  playlists!: EntityTable<Playlist, 'id'>
  settings!: EntityTable<Settings, 'id'>
  folders!: EntityTable<DocFolder, 'id'>
  recordings!: EntityTable<Recording, 'id'>
  stickers!: EntityTable<Sticker, 'id'>
  trash!: EntityTable<TrashItem, 'id'>
  versions!: EntityTable<DocVersion, 'id'>
  handwritings!: EntityTable<Handwriting, 'id'>
  cards!: EntityTable<Flashcard, 'id'>
  syncOutbox!: EntityTable<SyncOutboxEntry, 'k'>
  syncMeta!: EntityTable<{ key: string; value: unknown }, 'key'>

  constructor(name = 'orbit') {
    super(name)
    this.version(1).stores({
      workspaces: 'id, name',
      boards: 'id, workspaceId, projectId, plannerDate, updatedAt',
      canvasObjects: 'id, ownerId, type, [ownerId+type]',
      documents: 'id, workspaceId, projectId, linkedDate, updatedAt',
      files: 'id',
      thumbs: 'key',
      tasks: 'id, status, dueDate, projectId, completedAt, scheduledStart, updatedAt',
      projects: 'id, status',
      goals: 'id',
      events: 'id, start, end',
      habits: 'id',
      habitLogs: 'id, habitId, date',
      dayPlans: 'date',
      focusSessions: 'id, date, taskId, projectId, startedAt',
      notes: 'id, workspaceId, projectId, updatedAt',
      videoCategories: 'id',
      videos: 'id, videoId, categoryId, createdAt',
      playlists: 'id',
      settings: 'id',
    })
    // v2: real (nestable) document folders; migrate v1 free-text folder names.
    this.version(2)
      .stores({
        documents: 'id, workspaceId, projectId, linkedDate, updatedAt, folderId',
        folders: 'id, parentId, name',
      })
      .upgrade(async (tx) => {
        const byName = new Map<string, string>()
        const now = new Date().toISOString()
        await tx
          .table('documents')
          .toCollection()
          .modify((d: OrbitDocument) => {
            if (!d.folder || d.folderId) return
            let id = byName.get(d.folder)
            if (!id) {
              id = Math.random().toString(36).slice(2, 14)
              byName.set(d.folder, id)
            }
            d.folderId = id
          })
        for (const [name, id] of byName) await tx.table('folders').add({ id, name, color: '#0a84ff', createdAt: now, updatedAt: now })
      })
    // v3: audio recordings synced with ink
    this.version(3).stores({ recordings: 'id, ownerKey, createdAt' })
    // v4: sticker library
    this.version(4).stores({ stickers: 'id, createdAt' })
    // v5: cloud sync — local change log (one entry per changed record) and sync state
    this.version(5).stores({ syncOutbox: '&k, at', syncMeta: 'key' })
    // Recycle Bin
    this.version(6).stores({ trash: 'id, kind, itemId, deletedAt' })
    // Version history (this iPad only)
    this.version(7).stores({ versions: 'id, docId, at' })
    // Flashcards (spaced review)
    this.version(8).stores({ cards: 'id, deck, due' })
    // My handwriting (letters written once, used to write typed text as ink)
    this.version(9).stores({ handwritings: 'id, updatedAt' })
  }
}

export const db = new OrbitDB()
watchPages(db.documents)
