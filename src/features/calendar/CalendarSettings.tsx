/* Settings → Calendars: one row that opens a sheet to connect and choose the device's calendars. */
import { isAndroidApp } from '../../native'
import { useEffect, useState } from 'react'
import { CalendarCheck, CalendarDays, CalendarX, ChevronRight } from 'lucide-react'
import { GlassButton, GlassDialog, GlassPanel, toast } from '../../components/glass'
import { GlassSwitch } from '../../components/glass/Switch'
import { deviceCalendarsAvailable } from './device'
import { ORBIT, accountOf, shownCalendars, connectDeviceCalendars, setAccountShown, disconnectDeviceCalendars, loadCalendars, setCalendarShown, setDefaultCalendar, useCalendars, writableTargets } from './events'

export function CalendarSettings() {
  const s = useCalendars()
  const [sheet, setSheet] = useState(false)
  useEffect(() => {
    void loadCalendars()
  }, [])
  if (!deviceCalendarsAvailable())
    return (
      <GlassPanel>
        <div className="p-4 text-[13px] text-[var(--text-2)]" data-testid="calendars-web">
          Your iPad and Android calendars (iCloud, Google, Outlook and work accounts set up on the device) can be shown in the Planner in the Samut app. Open Settings → Calendars there.
        </div>
      </GlassPanel>
    )
  const ready = s.connected && s.access === 'granted'
  const accounts = new Set(shownCalendars().map((c) => accountOf(c))).size
  const cals = shownCalendars().length
  const summary = !ready ? 'Not connected' : accounts === 0 ? 'Connected · no accounts switched on' : `${accounts} account${accounts === 1 ? '' : 's'} · ${cals} calendar${cals === 1 ? '' : 's'} in the Planner`
  return (
    <GlassPanel>
      <button className="flex w-full items-center gap-3 px-4 py-3 text-left" onClick={() => setSheet(true)} data-testid="calendars-open">
        <CalendarDays size={20} className="shrink-0 text-[var(--accent-text)]" />
        <div className="min-w-0 flex-1">
          <div className="text-[15px] font-medium">Device calendars</div>
          <div className="truncate text-[12px] text-[var(--text-2)]" data-testid="calendars-summary">
            {summary}
          </div>
        </div>
        <ChevronRight size={18} className="shrink-0 text-[var(--text-3)]" />
      </button>
      <GlassDialog open={sheet} onClose={() => setSheet(false)} title="Calendars" width={480}>
        <CalendarSheet />
      </GlassDialog>
    </GlassPanel>
  )
}

function CalendarSheet() {
  const s = useCalendars()
  const [busy, setBusy] = useState(false)
  /** accounts opened with their arrow (all folded at first, to keep the list short) */
  const [open, setOpen] = useState<string[]>([])
  if (!s.connected || s.access !== 'granted')
    return (
      <div>
        <div className="flex flex-wrap items-center gap-3" data-testid="calendars-connect">
          <CalendarCheck size={22} className="shrink-0 text-[var(--accent-text)]" />
          <div className="min-w-0 flex-1">
            <div className="text-[15px] font-medium">Show your calendars in the Planner</div>
            <div className="text-[12px] text-[var(--text-2)]">
              {s.connected && s.access === 'denied'
                ? 'Samut no longer has access to your calendars. Allow it in the device’s Settings → Samut → Calendars, then come back.'
                : `Uses the calendars already on this device — ${isAndroidApp ? '' : 'iCloud, '}Google, Outlook / Microsoft 365 and work accounts. Events you change in Samut are saved there too.`}
            </div>
          </div>
          <GlassButton
            variant="primary"
            disabled={busy}
            data-testid="calendars-connect-button"
            onClick={async () => {
              setBusy(true)
              try {
                const a = await connectDeviceCalendars()
                if (a === 'denied') toast('Calendar access was turned down. You can allow it in the device’s Settings → Samut.', 'error')
              } catch (e) {
                toast(e instanceof Error ? e.message : 'Couldn’t open your calendars.', 'error')
              } finally {
                setBusy(false)
              }
            }}
          >
            Connect calendars
          </GlassButton>
        </div>
      </div>
    )

  const byAccount = new Map<string, typeof s.calendars>()
  for (const c of s.calendars) byAccount.set(accountOf(c), [...(byAccount.get(accountOf(c)) ?? []), c])
  const targets = writableTargets()
  return (
    <GlassPanel>
      <div className="flex flex-col gap-3" data-testid="calendars-list">
        {s.calendars.length === 0 && <p className="text-[13px] text-[var(--text-2)]">No calendars on this device yet. Add an account in the device’s Settings (Accounts / Calendar), then come back.</p>}
        {s.calendars.length > 0 && <p className="text-[12px] text-[var(--text-2)]">Switch on the accounts you want in the Planner. Tap an account to choose its calendars.</p>}
        {[...byAccount.entries()].map(([account, cals]) => {
          const on = s.accounts.includes(account)
          const expanded = open.includes(account)
          return (
            <div key={account} className="rounded-[12px] bg-[var(--hover)] px-3" data-testid="calendar-account">
              <div className="flex h-12 items-center gap-2">
                <button
                  className="flex min-w-0 flex-1 items-center gap-2 text-left"
                  aria-expanded={expanded}
                  aria-label={`${expanded ? 'Hide' : 'Show'} calendars of ${account}`}
                  onClick={() => setOpen(expanded ? open.filter((a) => a !== account) : [...open, account])}
                >
                  <ChevronRight size={16} className={`shrink-0 text-[var(--text-3)] transition-transform ${expanded ? 'rotate-90' : ''}`} />
                  <span className="min-w-0 flex-1 truncate text-[14px] font-medium">{account}</span>
                </button>
                <span className="text-[12px] text-[var(--text-3)]">
                  {on ? `${cals.filter((c) => !s.hidden.includes(c.id)).length} of ${cals.length}` : `${cals.length} calendar${cals.length === 1 ? '' : 's'}`}
                </span>
                <GlassSwitch label={`Show ${account}`} checked={on} onChange={(v) => setAccountShown(account, v)} />
              </div>
              {expanded && (
                <div className={`border-t hairline pb-1 pl-6 ${on ? '' : 'opacity-50'}`}>
                  {cals.map((c) => (
                    <div key={c.id} className="flex h-11 items-center gap-3">
                      <span className="h-3 w-3 shrink-0 rounded-full" style={{ background: c.color }} />
                      <span className="min-w-0 flex-1 truncate text-[14px]">
                        {c.title}
                        {!c.writable && <span className="text-[12px] text-[var(--text-3)]"> · read-only</span>}
                      </span>
                      <GlassSwitch label={`Show ${c.title}`} checked={!s.hidden.includes(c.id)} onChange={(v) => setCalendarShown(c.id, v)} />
                    </div>
                  ))}
                </div>
              )}
            </div>
          )
        })}
        {targets.length > 1 && (
          <label className="flex flex-wrap items-center justify-between gap-2 border-t hairline pt-3 text-[14px]">
            New events go to
            <select className="field h-9 min-h-9 max-w-[60%] py-1" value={targets.some((t) => t.id === s.target) ? s.target : ORBIT} onChange={(e) => setDefaultCalendar(e.target.value)} data-testid="calendars-default">
              {targets.map((t) => (
                <option key={t.id} value={t.id}>
                  {t.label}
                </option>
              ))}
            </select>
          </label>
        )}
        <p className="text-[12px] text-[var(--text-3)]">Calendar events stay in your calendar accounts and are read live on this device; they aren’t copied into Samut’s sync. Repeating events are shown but changed in your calendar app.</p>
        <div>
          <GlassButton size="sm" variant="ghost" icon={<CalendarX size={15} />} onClick={disconnectDeviceCalendars} data-testid="calendars-disconnect">
            Stop showing calendars
          </GlassButton>
        </div>
      </div>
    </GlassPanel>
  )
}
