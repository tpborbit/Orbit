import Dexie, { type EntityTable } from 'dexie'
import type {
  Board,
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
  }
}

export const db = new OrbitDB()
