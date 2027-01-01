/* Where the walkthrough's steps point and when they are done (ShellWalkSteps.swift, on the web pages). The words are
 * in samut-walk.json, under the same ids. Buttons keep their English names in Thai too: that is what is written on them. */
import { useHiddenNav } from '../../app/hiddenNav'
import { closeMenu } from '../../app/paper'
import { db } from '../../db/db'
import { useNativeEditorOpen } from '../nativeEditor/openState'
import { any, q, section, testid, visible, worded } from './find'

export interface WalkStep {
  id: string
  /** the thing to light; none: nothing to light */
  find?: () => HTMLElement | null
  /** the person did it: on to the next. None: only something to read */
  done?: () => boolean
  /** where this happens (runs as the step starts) */
  before?: () => void
  /** what a person would do here (Next does it when the steps after need it) */
  act?: () => void
  /** Next does it and waits until it is done (the steps after happen on what it opens) */
  waits?: boolean
  skip?: () => boolean
  /** no light, a card in the middle */
  plain?: boolean
  /** worth waiting longer for */
  patient?: boolean
  next?: 'start' | 'done'
  /** light only the upper part, leaving room for the card (a page to write on) */
  roomBelow?: boolean
  /** the card keeps to the bottom (a sheet whose button is at its top) */
  low?: boolean
}

/** kept up to date while a tour runs */
export const counts = { tasks: -1, ink: -1 }
export async function count() {
  const [tasks, ink] = await Promise.all([db.tasks.count(), db.canvasObjects.count()])
  counts.tasks = tasks
  counts.ink = ink
}
const grew = (what: 'tasks' | 'ink') => {
  let was = -1
  return () => {
    if (was < 0) was = counts[what]
    return was >= 0 && counts[what] > was
  }
}

export const at = () => location.hash.replace(/^#/, '').split('?')[0] || '/'
export const editorOpen = () => useNativeEditorOpen.getState().open || /^#\/(doc|board)\//.test(location.hash)

/** this page, with nothing open over it */
export function be(route: string) {
  closeMenu()
  if (q('[role="dialog"]')) window.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', bubbles: true }))
  if (at() !== route) location.hash = `#${route}`
}

const hidden = (to: string) => () => useHiddenNav.getState().hidden.includes(to)
const click = (f: () => HTMLElement | null) => () => f()?.click()

const TAB: Record<string, [string, string]> = { '/documents': ['notebooks', 'Notebooks'], '/': ['today', 'Today'], '/focus': ['focus', 'Focus'] }

/** a page's tab: the paper tabs, the phone bar (or its More menu), or the row in the sidebar */
function tab(to: string) {
  const [k, name] = TAB[to]
  return () => {
    const paper = q(`[data-testid="paper-tab-${k}"]`)
    if (paper) return paper
    if (q('[data-testid="phone-bar"]')) return worded('[role="menuitem"]', name)() ?? worded('[data-testid="phone-bar"] button', name)() ?? worded('[data-testid="phone-bar"] button', 'More')()
    return q(`aside[aria-label="Primary"] [data-nav="${to}"]`)
  }
}

const go = (id: string, to: string, from: string, extra: Partial<WalkStep> = {}): WalkStep => ({
  id,
  find: tab(to),
  done: () => at() === to && !editorOpen(),
  act: () => be(to),
  before: () => be(from),
  patient: true,
  ...extra,
})
const read = (id: string, route: string, find: WalkStep['find'], extra: Partial<WalkStep> = {}): WalkStep => ({ id, find, before: () => be(route), ...extra })
const plain = (id: string, extra: Partial<WalkStep> = {}): WalkStep => ({ id, plain: true, before: () => be('/'), ...extra })

const sheet = testid('new-notebook')
const newButton = testid('shell-new-notebook')
const backButton = any('button[aria-label="Back"]')

function main(): WalkStep[] {
  const native = () => useNativeEditorOpen.getState().open
  const wrote = grew('ink')
  const added = grew('tasks')
  const focusHidden = hidden('/focus')
  return [
    plain('hello', { next: 'start' }),
    go('tab-notebooks', '/documents', '/'),
    { id: 'new-notebook', find: newButton, done: () => !!sheet(), act: click(newButton), before: () => be('/documents'), patient: true },
    { id: 'create', find: sheet, done: editorOpen, act: click(testid('create-notebook')), waits: true, patient: true, low: true },
    // (the Android editor is over the page: its own Java card does these three, and this one waits)
    { id: 'write', find: testid('canvas'), done: wrote, skip: () => !editorOpen() || native(), roomBelow: true, patient: true },
    // (two and three fingers are the Android editor's)
    { id: 'undo', skip: () => true },
    { id: 'back', find: backButton, done: () => !editorOpen(), act: () => be('/documents'), skip: () => !editorOpen() },
    go('tab-today', '/', '/documents'),
    { id: 'add-task', find: testid('shell-today-add'), done: added, before: () => be('/'), patient: true },
    go('tab-focus', '/focus', '/', { skip: focusHidden }),
    read('rooms', '/focus', any('[role="radiogroup"][aria-label="Rooms"]'), { skip: focusHidden }),
    read('start-focus', '/focus', any('.fr-main'), { skip: focusHidden }),
    plain('bye'),
  ]
}

function notebooks(): WalkStep[] {
  const r = '/documents'
  return [
    read('nb-more', r, testid('shell-more')),
    read('nb-folder', r, testid('new-folder')),
    read('nb-import', r, testid('import-pdf')),
    read('nb-new', r, newButton),
    read('nb-search', r, testid('library-search')),
    read('nb-select', r, testid('select-docs')),
    read('nb-hold', r, any('[data-testid="doc-card"]', '[data-testid="folder-card"]')),
  ]
}

function today(): WalkStep[] {
  const r = '/'
  return [
    read('td-day', r, section('Your day')),
    read('td-plan', r, section('Today’s plan')),
    read('td-log', r, testid('study-log')),
    read('td-week', r, section('This week')),
    read('td-cards', r, section('Flashcards')),
    read('td-custom', r, worded('button', 'Customise')),
  ]
}

function tasks(): WalkStep[] {
  const r = '/tasks'
  return [
    { id: 'tk-add', find: testid('shell-task-add'), done: grew('tasks'), before: () => be(r), patient: true },
    read('tk-lists', r, any('.pp-chips')),
    read('tk-exam', r, testid('add-exam')),
    read('tk-project', r, worded('.pp-actions button', 'Projects')),
  ]
}

function planner(): WalkStep[] {
  const r = '/planner'
  const seg = any('[role="radiogroup"][aria-label="Day, week or month"]')
  let was = ''
  return [
    {
      id: 'pl-range',
      find: seg,
      before: () => be(r),
      done: () => {
        const on = seg()?.querySelector('[aria-checked="true"]')?.textContent ?? ''
        if (!was) was = on
        return !!on && on !== was
      },
      patient: true,
    },
    read('pl-event', r, worded('button', 'Add event')),
    read('pl-move', r, testid('planner-current')),
  ]
}

function focus(): WalkStep[] {
  const r = '/focus'
  return [
    read('fo-rooms', r, any('[role="radiogroup"][aria-label="Rooms"]')),
    read('fo-length', r, testid('focus-line')),
    read('fo-work', r, testid('focus-work')),
    read('fo-order', r, any('[data-testid="focus-order"]', '[data-testid="focus-colour"]', '[data-testid="focus-video"]')),
    read('fo-gear', r, any('[aria-label="Focus settings"]')),
    read('fo-start', r, any('.fr-main')),
  ]
}

function study(): WalkStep[] {
  const r = '/study'
  return [
    read('st-add', r, testid('add-video')),
    read('st-list', r, testid('new-playlist')),
    read('st-play', r, testid('video-card')),
    read('st-find', r, any('input[aria-label^="Search title"]')),
  ]
}

function cards(): WalkStep[] {
  const r = '/'
  return [
    read('cd-first', r, testid('cards-first')),
    read('cd-now', r, testid('cards-study-now')),
    read('cd-decks', r, testid('deck-stacks')),
    read('cd-remind', r, testid('cards-remind')),
    read('cd-import', r, section('Flashcards'), { next: 'done' }),
  ]
}

function settings(): WalkStep[] {
  // a narrow screen shows the list or one page: the list, for these
  const row = (id: string, page: string): WalkStep => ({ id, find: testid(`settings-${page}`), before: () => (location.hash.includes('?') && (location.hash = '#/settings'), be('/settings')) })
  return [row('se-look', 'appearance'), row('se-pets', 'pets'), row('se-hand', 'handwriting'), row('se-keep', 'keep'), row('se-help', 'about')]
}

export const PAGE_TOURS: Record<string, () => WalkStep[]> = { main, notebooks, today, tasks, planner, focus, study, cards, settings }

/** can the step's thing be seen now? */
export const showing = (s: WalkStep) => {
  const e = s.find?.()
  return e ? visible(e) : null
}
