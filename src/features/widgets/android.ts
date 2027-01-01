/* Android Home screen widgets: write what they show a moment after a change, carry out what was pressed on them, and
 * open what was tapped. (The iPad's side of this is Shell/OrbitWidgets.swift.) */
import { liveQuery } from 'dexie'
import { addDays } from 'date-fns'
import { db } from '../../db/db'
import { createTask, DEFAULT_SETTINGS, normalizeSettings } from '../../db/repo'
import { askText } from '../../app/paper/ask'
import type { CalendarEvent, Settings } from '../../db/types'
import { PAPER_PALETTES, uiStyleOf } from '../../lib/accent'
import { toDateKey } from '../../lib/util'
import { OrbitNative, isAndroidApp } from '../../native'
import { UNLIMITED_MS, useFocus } from '../../stores/focus'
import { listEvents } from '../calendar/device'
import { ownEvents, shownCalendars, useCalendars } from '../calendar/events'
import { getDayNotebook } from '../nativeShell/nativeShell'
import { runWidgetActions, type WidgetAction } from '../nativeShell/widgets'
import { widgetRows, widgetSnapshot, type WidgetLook } from './snapshot'

export function widgetLook(s: Settings): WidgetLook {
  const style = uiStyleOf(s)
  const paper = style === 'paper'
  const p = paper && s.paperPalette ? PAPER_PALETTES[s.paperPalette] : undefined
  const tabs = p ? [p.mid, p.dark, p.sand, p.light, '#e0d8cb'] : ['#b9c7cb', '#4a3b30', '#c9b08a', '#e7c9cb', '#e0d8cb']
  if (paper) return { paper, night: false, accent: p?.dark ?? '#a85636', accentDark: p?.inkDark ?? '#d9805c', tabs }
  if (style === 'minimal') return { paper, night: false, accent: '#111111', accentDark: '#f2f2f2', tabs }
  // Original and Cute: the accent the app is showing
  const now = (typeof document !== 'undefined' && getComputedStyle(document.documentElement).getPropertyValue('--accent').trim()) || '#0a84ff'
  return { paper, night: style === 'midnight', accent: now, accentDark: now, tabs }
}

let busy = false
let again = false
let last = ''

async function write() {
  if (busy) return void (again = true)
  busy = true
  try {
    const now = new Date()
    const settings = normalizeSettings((await db.settings.get('settings')) ?? DEFAULT_SETTINGS)
    const d0 = new Date(now.getFullYear(), now.getMonth(), now.getDate()).getTime()
    const to = addDays(d0, 3).getTime()
    const events: CalendarEvent[] = await ownEvents(d0, to)
    const shown = shownCalendars()
    if (shown.length) {
      const byId = new Map(shown.map((c) => [c.id, c]))
      for (const r of await listEvents(d0, to, [...byId.keys()]).catch(() => []))
        events.push({ id: `dev-${r.id}`, title: r.title || '(No title)', start: r.start, end: r.end, allDay: r.allDay, color: byId.get(r.calendarId)?.color ?? '#8e8e93', location: r.location } as CalendarEvent)
    }
    const timer = useFocus.getState().timer
    const s = widgetSnapshot({ now, look: widgetLook(settings), events, settings, timer, noLimit: timer.plannedMs === UNLIMITED_MS, ...(await widgetRows(now)) })
    const json = JSON.stringify(s)
    if (json !== last) {
      await OrbitNative.widgetsData({ json })
      last = json
    }
  } catch (e) {
    console.warn('[samut] widgets', e)
  } finally {
    busy = false
    if (again) {
      again = false
      void write()
    }
  }
}

/** what was pressed on the widgets while Samut wasn't looking */
async function drain() {
  try {
    const { json } = await OrbitNative.widgetActions()
    const list = JSON.parse(json || '[]') as WidgetAction[]
    if (!list.length) return
    const ids = await runWidgetActions(list)
    if (ids.length) await OrbitNative.widgetDone({ ids })
    last = ''
  } catch (e) {
    console.warn('[samut] widgets', e)
  }
}

/** where a tapped widget leads */
export function widgetPath(place: string, id = ''): string {
  if (place === 'last' && id) return `/doc/${id}`
  const to: Record<string, string> = { today: '/', cards: '/?study=1', addtask: '/', tasks: '/tasks', exam: '/tasks', addexam: '/tasks', planexam: '/tasks', focus: '/focus', week: '/analytics', notebooks: '/documents' }
  return to[place] ?? '/'
}

export function startWidgets(): () => void {
  if (!isAndroidApp) return () => {}
  let wait = 0
  const soon = () => {
    window.clearTimeout(wait)
    wait = window.setTimeout(() => void write(), 1200)
  }
  const a = liveQuery(async () => {
    // any change to what the widgets show
    await Promise.all([db.tasks.toArray(), db.cards.count(), db.documents.toArray(), db.focusSessions.count(), db.events.toArray(), db.settings.get('settings'), db.cards.where('due').belowOrEqual(toDateKey()).count().catch(() => 0)])
    return Date.now()
  }).subscribe(soon)
  const b = useFocus.subscribe((x, y) => x.timer !== y.timer && soon())
  const c = useCalendars.subscribe(soon)
  const look = () => {
    if (document.visibilityState === 'visible') void drain().then(soon)
    else void write()
  }
  document.addEventListener('visibilitychange', look)
  const pressed = OrbitNative.addListener('widgetPressed', () => void drain().then(soon))
  const tapped = OrbitNative.addListener('widgetOpen', (d) => {
    if (d.place === 'quicknote') {
      void getDayNotebook(toDateKey()).then((n) => (location.hash = `#/doc/${n.id}`))
      return
    }
    location.hash = `#${widgetPath(d.place, d.id)}`
    if (d.place === 'addtask')
      askText({
        title: 'Add to today’s plan',
        placeholder: 'Read chapter 4',
        button: 'Add',
        done: (v) => {
          if (v.trim()) void createTask({ title: v.trim(), dueDate: toDateKey() })
        },
      })
  })
  void drain().then(soon)
  return () => {
    window.clearTimeout(wait)
    a.unsubscribe()
    b()
    c()
    document.removeEventListener('visibilitychange', look)
    void pressed.then((h) => h.remove())
    void tapped.then((h) => h.remove())
  }
}
