/* Add or change an event, as on the iPad (ShellEvent.swift): title, place, all day, start and end, repeat, which
 * calendar (Samut's or one of the phone's), colour, two alerts, a link and notes. */
import { useState, type ReactNode } from 'react'
import { addMonths, format, startOfDay } from 'date-fns'
import { ChevronRight, Link as LinkIcon, MapPin } from 'lucide-react'
import { db } from '../../db/db'
import type { CalendarEvent, RepeatRule } from '../../db/types'
import { openMenu, PaperGroup, PaperSheet, PaperToggle } from '../../app/paper'
import { confirmDialog } from '../../components/glass/confirm'
import { toast } from '../../components/glass/toast'
import { fromDateKey, newId, nowIso, toDateKey } from '../../lib/util'
import { ORBIT, connectDeviceCalendars, deletePlannerEvent, savePlannerEvent, useCalendars, withDays, writableTargets, type PlannerEvent } from './events'
import { deleteDeviceEvent, deviceCalendarsAvailable } from './device'

const REPEATS: Array<[string, string]> = [
  ['', 'Never'],
  ['daily', 'Every day'],
  ['weekdays', 'Every weekday (Mon–Fri)'],
  ['weekly', 'Every week'],
  ['biweekly', 'Every 2 weeks'],
  ['monthly', 'Every month'],
  ['yearly', 'Every year'],
]
export const ALERTS: Array<[number, string]> = [
  [0, 'At time of event'],
  [5, '5 minutes before'],
  [10, '10 minutes before'],
  [15, '15 minutes before'],
  [30, '30 minutes before'],
  [60, '1 hour before'],
  [120, '2 hours before'],
  [1440, '1 day before'],
  [2880, '2 days before'],
  [10080, '1 week before'],
]
const COLOURS: Array<[string, string]> = [
  ['#0a84ff', 'Blue'],
  ['#ff3b30', 'Red'],
  ['#ff9500', 'Orange'],
  ['#ffcc00', 'Yellow'],
  ['#34c759', 'Green'],
  ['#30b0c7', 'Teal'],
  ['#af52de', 'Purple'],
  ['#ff2d55', 'Pink'],
  ['#a2845e', 'Brown'],
  ['#8e8e93', 'Grey'],
]
const TARGET = 'orbit-event-target'

const dot = (c: string) => <span className="inline-block h-3 w-3 shrink-0 rounded-full" style={{ background: c }} />

/** `event` null: a new one starting at `start` */
export function EventSheet({ event, start, onClose }: { event: PlannerEvent | null; start: number; onClose: () => void }) {
  useCalendars((s) => s.calendars)
  const targets = writableTargets()
  const ext = event?.ext
  const readOnly = !!ext && !ext.editable
  const [e, setE] = useState<PlannerEvent>(() => event ?? { id: newId(), title: '', start, end: start + 3_600_000, allDay: false, color: '#0a84ff', notes: '', createdAt: nowIso(), updatedAt: nowIso() })
  const [target, setTarget] = useState(() => {
    if (event) return ext ? ext.calendarId : ORBIT
    const last = localStorage.getItem(TARGET) ?? ORBIT
    return targets.some((t) => t.id === last) ? last : ORBIT
  })
  const patch = (p: Partial<PlannerEvent>) => setE((x) => ({ ...x, ...p }))
  const alerts = e.alerts ?? []
  // an all-day end is shown as the last day, not the day after
  const lastDay = e.allDay ? Math.max(e.start, startOfDay(e.end - 1).getTime()) : e.end

  const save = async () => {
    const s = e.allDay ? startOfDay(e.start).getTime() : e.start
    let end = e.allDay ? startOfDay(Math.max(e.end - 1, e.start)).getTime() + 86_400_000 : e.end
    if (end <= s) end = s + 3_600_000
    const { ext: _ext, ...own } = e
    const fields: PlannerEvent = { ...own, title: e.title.trim() || 'Event', start: s, end, location: e.location?.trim() || undefined, url: e.url?.trim() || undefined, repeatUntil: e.repeat ? e.repeatUntil : undefined, alerts: alerts.length ? alerts : undefined }
    const from = event ? (ext ? ext.calendarId : ORBIT) : ''
    try {
      if (from && from !== target) {
        // moved to another calendar: made there, then taken off the old one
        if (target === ORBIT) await db.events.put(withDays({ ...fields, id: newId(), createdAt: nowIso(), updatedAt: nowIso() } as CalendarEvent))
        else await savePlannerEvent(fields, target)
        if (ext) await deleteDeviceEvent(ext.eventId).catch(() => {})
        else await db.events.delete(e.id.split('@')[0])
      } else if (ext) await savePlannerEvent({ ...fields, ext }, ORBIT, ext.recurring ? Number(e.id.split(':').pop()) || undefined : undefined)
      else await savePlannerEvent(fields, target)
      localStorage.setItem(TARGET, target)
      onClose()
    } catch (err) {
      toast(`The event couldn’t be saved: ${err instanceof Error ? err.message : err}`, 'error')
    }
  }
  const remove = async () => {
    const repeats = !!e.repeat || !!ext?.recurring
    if (!(await confirmDialog({ title: `Delete “${e.title}”?`, body: repeats ? 'Every repeat of it is deleted.' : ext ? 'It’s also removed from your phone’s calendar.' : '', confirmLabel: 'Delete', danger: true }))) return
    try {
      await deletePlannerEvent(e)
      onClose()
    } catch (err) {
      toast(`It couldn’t be deleted: ${err instanceof Error ? err.message : err}`, 'error')
    }
  }

  const menuRow = (label: string, value: ReactNode, items: Array<{ label: string; checked: boolean; icon?: ReactNode; onClick: () => void }>) => (
    <button type="button" className="pp-row" disabled={readOnly} aria-label={label} onClick={(ev) => openMenu(ev.currentTarget, items, label)}>
      <span className="pp-row-label">{label}</span>
      <span className="flex items-center gap-2 text-[var(--text-2)]">{value}</span>
      {!readOnly && <ChevronRight size={16} className="text-[var(--text-3)]" />}
    </button>
  )
  const input = 'min-h-12 min-w-0 flex-1 bg-transparent text-[16px] outline-none'
  const when = (label: string, ms: number, set: (v: number) => void) => (
    <label className="pp-row">
      <span className="pp-row-label">{label}</span>
      <input
        type={e.allDay ? 'date' : 'datetime-local'}
        disabled={readOnly}
        className="bg-transparent text-[15px] outline-none"
        value={format(ms, e.allDay ? 'yyyy-MM-dd' : "yyyy-MM-dd'T'HH:mm")}
        onChange={(x) => x.target.value && set(e.allDay ? fromDateKey(x.target.value).getTime() : new Date(x.target.value).getTime())}
      />
    </label>
  )
  const calendar = targets.find((t) => t.id === target) ?? (ext ? { id: ext.calendarId, label: ext.calendarName, color: e.color } : targets[0])
  const alertItems = (i: number) => [
    { label: 'None', checked: alerts.length <= i, onClick: () => patch({ alerts: alerts.filter((_, k) => k !== i) }) },
    ...ALERTS.map(([m, label]) => ({ label, checked: alerts[i] === m, onClick: () => patch({ alerts: alerts.length > i ? alerts.map((a, k) => (k === i ? m : a)) : [...alerts, m] }) })),
  ]
  const alertText = (i: number) => (alerts.length > i ? (ALERTS.find((a) => a[0] === alerts[i])?.[1] ?? `${alerts[i]} minutes before`) : 'None')
  return (
    <PaperSheet open onClose={onClose} title={event ? 'Event' : 'New event'} width={560} confirm={readOnly ? undefined : { label: event ? 'Save' : 'Add', onClick: () => void save(), testid: 'event-save' }} testid="event-editor">
      <PaperGroup>
        <div className="pp-row">
          <input className={`${input} text-[18px] font-semibold`} placeholder="Title" aria-label="Title" autoCapitalize="sentences" disabled={readOnly} value={e.title} onChange={(x) => patch({ title: x.target.value })} data-autofocus={event ? undefined : true} data-testid="event-title" />
        </div>
        <div className="pp-row">
          <MapPin size={17} className="text-[var(--text-2)]" />
          <input className={input} placeholder="Location or video call" aria-label="Location or video call" disabled={readOnly} value={e.location ?? ''} onChange={(x) => patch({ location: x.target.value })} />
        </div>
      </PaperGroup>
      <PaperGroup title="When" note={ext?.recurring ? 'This repeats: a change applies to this time and the later ones.' : event && e.repeat ? 'This repeats: a change applies to every time.' : undefined}>
        <div className="pp-row">
          <span className="pp-row-label">All day</span>
          <PaperToggle
            on={e.allDay}
            label="All day"
            onChange={(on) => {
              if (readOnly) return
              const d = startOfDay(e.start).getTime()
              patch({ allDay: on, start: on ? d : d + 9 * 3_600_000, end: on ? d + 86_400_000 : d + 10 * 3_600_000 })
            }}
          />
        </div>
        {when('Starts', e.start, (v) => patch({ start: v, end: v + Math.max(e.allDay ? 86_400_000 : 900_000, e.end - e.start) }))}
        {when('Ends', lastDay, (v) => patch({ end: e.allDay ? v + 86_400_000 : v }))}
        {menuRow('Repeat', REPEATS.find((r) => r[0] === (e.repeat ?? ''))?.[1] ?? 'Never', REPEATS.map(([k, label]) => ({ label, checked: (e.repeat ?? '') === k, onClick: () => patch({ repeat: (k || undefined) as RepeatRule | undefined }) })))}
        {!!e.repeat &&
          menuRow('End repeat', e.repeatUntil ? 'On date' : 'Never', [
            { label: 'Never', checked: !e.repeatUntil, onClick: () => patch({ repeatUntil: undefined }) },
            { label: 'On date', checked: !!e.repeatUntil, onClick: () => patch({ repeatUntil: e.repeatUntil ?? toDateKey(addMonths(e.start, 1)) }) },
          ])}
        {!!e.repeat && !!e.repeatUntil && (
          <label className="pp-row">
            <span className="pp-row-label">Last time</span>
            <input type="date" className="bg-transparent text-[15px]" disabled={readOnly} value={e.repeatUntil} onChange={(x) => x.target.value && patch({ repeatUntil: x.target.value })} />
          </label>
        )}
      </PaperGroup>
      <PaperGroup title="Calendar" note={event && !readOnly ? 'Pick another calendar to move the event there.' : undefined}>
        {menuRow(
          'Calendar',
          <>
            {dot(calendar.color)}
            {calendar.label}
          </>,
          targets.map((t) => ({ label: t.label, icon: dot(t.color), checked: t.id === target, onClick: () => setTarget(t.id) })),
        )}
        {targets.length <= 1 && deviceCalendarsAvailable() && (
          <button type="button" className="pp-row text-[var(--accent-text)]" data-testid="event-connect" onClick={() => void connectDeviceCalendars()}>
            <span className="pp-row-label">
              Show my Android calendars…<span className="block text-[12px] text-[var(--text-2)]">Google, Outlook and others on this phone</span>
            </span>
          </button>
        )}
        {target === ORBIT &&
          menuRow(
            'Colour',
            <>
              {dot(e.color)}
              {COLOURS.find((c) => c[0] === e.color)?.[1] ?? 'Custom'}
            </>,
            COLOURS.map(([hex, label]) => ({ label, icon: dot(hex), checked: hex === e.color, onClick: () => patch({ color: hex }) })),
          )}
      </PaperGroup>
      <PaperGroup title="Alerts" note={target !== ORBIT && alerts.length ? 'Your phone’s calendar reminds you.' : undefined}>
        {menuRow('Alert', alertText(0), alertItems(0))}
        {!!alerts.length && menuRow('Second alert', alertText(1), alertItems(1))}
      </PaperGroup>
      <PaperGroup title="More">
        <div className="pp-row">
          <LinkIcon size={17} className="text-[var(--text-2)]" />
          <input className={input} placeholder="URL" aria-label="URL" inputMode="url" autoCapitalize="none" disabled={readOnly} value={e.url ?? ''} onChange={(x) => patch({ url: x.target.value })} />
        </div>
        <div className="pp-row">
          <textarea className="min-h-28 w-full resize-none bg-transparent py-2 text-[16px] outline-none" placeholder="Notes" aria-label="Notes" disabled={readOnly} value={e.notes} onChange={(x) => patch({ notes: x.target.value })} />
        </div>
      </PaperGroup>
      {(event || readOnly) && (
        <PaperGroup>
          {readOnly ? (
            <div className="pp-row text-[var(--text-2)]">{ext?.recurring ? 'Repeating events: change them in the Calendar app' : 'This calendar is read-only: change it in the Calendar app'}</div>
          ) : (
            <button type="button" className="pp-row text-[var(--danger)]" onClick={() => void remove()} data-testid="event-delete">
              <span className="pp-row-label">Delete event</span>
            </button>
          )}
        </PaperGroup>
      )}
    </PaperSheet>
  )
}
