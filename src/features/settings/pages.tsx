/* What is on each Settings page: the same pages, groups and words as Shell/ShellSettings.swift. */
import { openWalkList } from '../walk/store'
import { useLiveQuery } from 'dexie-react-hooks'
import { formatDistanceToNow } from 'date-fns'
import { ArrowDown, ArrowUp, Bell, BookOpen, CalendarDays, Cloud, CloudAlert, CloudCheck, FileText, Lock, PanelLeft, Palette, PawPrint, PencilLine, RefreshCw, Signature, SlidersHorizontal, Smartphone, Sparkles, UserRound, WifiOff, HardDrive } from 'lucide-react'
import { useCallback, useEffect, useState, type ReactNode } from 'react'
import { useNavigate, useSearchParams } from 'react-router-dom'
import { NavCustomizer } from '../../app/NavCustomizer'
import { useHiddenNav } from '../../app/hiddenNav'
import { NAV } from '../../app/nav'
import { PaperButton, PaperGroup, PaperRow, PaperSheet, PaperToggle } from '../../app/paper'
import { PAPER_COLORS, PAPER_PATTERNS } from '../../canvas/paper'
import { TOOLBAR_ITEM_LABEL } from '../../canvas/ToolbarCustomizer'
import { useToolbarSide, type ToolbarSide } from '../../canvas/toolbarPosition'
import { confirmDialog, toast } from '../../components/glass'
import { db } from '../../db/db'
import { updateSettings } from '../../db/repo'
import type { AccentName, CuteAccentName, InputMode, PaperColor, PaperPattern, PhoneUiSize, Settings, ThemePref, ToolbarItem } from '../../db/types'
import { ACCENTS, ALWAYS_DARK, CUTE_ACCENTS, uiStyleOf } from '../../lib/accent'
import { backupFileName, deleteAllData, exportBackup, importBackup } from '../../lib/backup'
import { notebooksInCloud, setNotebooksInCloud } from '../../sync/held'
import { checkFolders, chooseFolder, fillFolders, foldersOff, forgetFolderNotes, useFolders } from '../sync/folderSync'
import { FONT_CHOICES, loadFont, normalizeFont } from '../../lib/fonts'
import { pickFile } from '../../lib/files'
import { downloadBlob, formatBytes } from '../../lib/util'
import { OrbitNative, backgroundSyncPreferred, isAndroidApp, isNativeApp, keepSyncingInBackground, setBackgroundSyncPreferred, type DevicePrefs } from '../../native'
import { AccessRequestsSection } from '../../sync/Access'
import { AccountChoice } from '../../sync/AccountSection'
import { adminFlag } from '../../sync/adminFlag'
import { exportHandwritingFont } from '../handwriting/exportFont'
import { planName, planVisible } from '../plan/offer'
import { PlanSheet } from '../plan/PlanSheet'
import { isTester } from '../plan/plan'
import { deleteMyAccount, signOut } from '../../sync/auth'
import { ACCOUNT_DELETE_READY, cloudConfigured, getBackend } from '../../sync/backend'
import { stillComing } from '../../sync/bring'
import { flushNotes, startSync, syncNow, useSync } from '../../sync/engine'
import { setNoAccount } from '../../sync/noAccount'
import { backupChanged, backupMissed, backupPlan, setBackupPlan } from '../backup/folderBackup'
import { accountOf, connectDeviceCalendars, disconnectDeviceCalendars, loadCalendars, setAccountShown, setCalendarShown, useCalendars } from '../calendar/events'
import { deviceCalendarsAvailable } from '../calendar/device'
import { HandwritingGrid } from '../handwriting/Grid'
import { defaultHandwritingId, setDefaultHandwriting, summary } from '../handwriting/store'
import { setNativeEditorEnabled, nativeEditorAvailable, nativeEditorEnabled } from '../nativeEditor/flags'
import { StylePicker } from '../style/StylePicker'
import { AppIcons } from './AppIcons'
import { PenColors, ColorSheet, useBarRows } from './colors'
import { PetsGrid } from './PetsGrid'
import { setTaskRemindersOn, taskRemindersOn } from '../tasks/reminders'
import { openHelp } from '../help/help'
import { buttonRow, choiceRow, infoRow, linkRow, menuRow, segmentRow, toggleRow, viewRow, type Group, type Page, type Row } from './ui'

const SITE = 'https://orbit-app-pb-e2c0.vercel.app'
const open = (url: string) => window.open(url, '_blank', 'noopener')

/** "this phone" / "this tablet" / "this device" */
export const deviceName = () => (!isAndroidApp ? 'device' : Math.min(screen.width, screen.height) < 600 ? 'phone' : 'tablet')

const rgb = (r: number, g: number, b: number) => `rgb(${r} ${g} ${b})`

function useTick() {
  const [n, set] = useState(0)
  return [n, useCallback(() => set((x) => x + 1), [])] as const
}

interface Backup {
  on: boolean
  targets: string[]
  last: number
  folder?: string
  keep?: number
}

export function useSettingsPages(s: Settings, go: (id: string) => void): { pages: Array<[string | null, Page[]]>; sheets: ReactNode } {
  const nav = useNavigate()
  const device = deviceName()
  const phone = device === 'phone' || (!isAndroidApp && window.innerWidth < 600)
  const pen = isAndroidApp ? 'S Pen' : 'Pencil'
  const style = uiStyleOf(s)
  const [tick, changed] = useTick()
  const sync = useSync()
  const signedIn = !!sync.user
  const email = sync.user?.email ?? ''
  const cal = useCalendars()
  const { side, setSide } = useToolbarSide()
  const hidden = useHiddenNav((x) => x.hidden)
  const show = useHiddenNav((x) => x.show)
  const hands = useLiveQuery(() => db.handwritings.toArray().then((l) => l.sort((a, b) => a.createdAt.localeCompare(b.createdAt))), []) ?? []
  const [usage, setUsage] = useState('')
  const [admin, setAdmin] = useState(false)
  const [backup, setBackup] = useState<Backup | null>(null)
  const [prefs, setPrefs] = useState<DevicePrefs>({ scratch: true, pencilPressure: 'normal', deskLight: '', deskDark: '' })
  const [crash, setCrash] = useState({ auto: false, sent: '', last: '' })
  const [busy, setBusy] = useState('')
  const [ask, setAsk] = useState<null | 'account' | 'all'>(null)
  const [typed, setTyped] = useState('')
  const [report, setReport] = useState<string | null>(null)
  const [grid, setGrid] = useState<{ id: string | null; learn?: boolean } | null>(null)
  // the Android notebook's "Edit letters…" and "Learn from my words" come here with the handwriting
  const [asked] = useSearchParams()
  useEffect(() => {
    const id = asked.get('hw')
    if (id) setGrid({ id, learn: asked.get('learn') === '1' })
    else if (asked.get('new') === '1') setGrid({ id: null })
  }, [asked])
  const [fontPick, setFontPick] = useState(false)
  const [plans, setPlans] = useState(false)
  const [tryFree, setTryFree] = useState(() => localStorage.getItem('samut-try-free') === '1')
  const exportFont = async (id: string) => {
    setFontPick(false)
    toast('Making your font…')
    try {
      if (!(await exportHandwritingFont(id))) toast('Write some letters first', 'error')
    } catch {
      toast('The font couldn’t be made', 'error')
    }
  }
  const [desk, setDesk] = useState<null | 'deskLight' | 'deskDark'>(null)
  const bars = useBarRows(s, changed)
  // Android: the one sync folder (features/sync/folderSync.ts)
  const folders = useFolders()
  const [folder, setFolder] = useState({ name: '', on: false })
  useEffect(() => {
    if (!isAndroidApp) return
    void OrbitNative.syncSlots()
      .then((r) => setFolder({ name: r.slots[0]?.folder ?? '', on: (r.wanted ?? r.on).length > 0 }))
      .catch(() => {})
  }, [tick, folders.on.length, folders.phase])

  useEffect(() => {
    FONT_CHOICES.forEach((f) => void loadFont(f.id))
    void loadCalendars()
    void navigator.storage?.estimate?.().then((e) => setUsage(formatBytes(e.usage ?? 0)))
    if (isAndroidApp) {
      void OrbitNative.devicePrefs({}).then(setPrefs).catch(() => {})
      void OrbitNative.crashInfo({}).then(setCrash).catch(() => {})
    }
  }, [])
  useEffect(() => {
    if (!signedIn) return setAdmin(false)
    const flag = adminFlag(async () => (await getBackend()?.isAdmin?.()) ?? false, () => setAdmin(flag(sync.user?.id)))
    setAdmin(flag(sync.user?.id))
  }, [signedIn, sync.user?.id])
  const readBackup = useCallback(() => void (isNativeApp ? OrbitNative.backupTargets().then(setBackup).catch(() => setBackup(null)) : null), [])
  useEffect(() => readBackup(), [readBackup, tick])

  const setPref = (p: Partial<DevicePrefs>) => {
    setPrefs((x) => ({ ...x, ...p }))
    void OrbitNative.devicePrefs({ set: p }).then(setPrefs).catch(() => {})
  }
  const patch = (p: Partial<Settings>) => void updateSettings(p)

  // ---- account
  const ago = sync.lastSync ? formatDistanceToNow(sync.lastSync, { addSuffix: true }) : ''
  let status =
    sync.state === 'syncing' ? 'Syncing…' : sync.state === 'offline' ? `Offline · changes wait on this ${device}` : sync.state === 'error' ? `Couldn't sync: ${sync.error}` : sync.state === 'choose' ? 'Choose what to do with this device’s notebooks' : ago ? `Up to date · synced ${ago}` : 'Up to date'
  if (sync.pending > 0) status += ` · ${sync.pending} waiting`
  const signInNow = () => {
    if (!navigator.onLine) return toast('Connect to the internet to sign in.', 'error')
    setNoAccount(false)
    void startSync()
  }
  const account: Row[] = !cloudConfigured
    ? [infoRow('Cloud sync', 'Not switched on yet')]
    : !signedIn
      ? [linkRow('Sign in', 'Sign in to sync with your other devices', signInNow)]
      : [
          infoRow('Signed in as', email, 'account-email'),
          buttonRow('Sync', status, 'Sync now', () => void syncNow(), false, 'sync-now'),
          buttonRow(
            'Sign out',
            `Your notebooks stay on this ${device}`,
            'Sign out',
            async () => {
              if (await confirmDialog({ title: `Sign out of ${email}?`, body: `Your notebooks stay on this ${device}; they stop syncing until you sign in again.`, confirmLabel: 'Sign out', danger: true })) await signOut()
            },
            true,
            'sign-out',
          ),
          ...(admin ? [viewRow('access', 'Access requests People asking to join', <AccessRequestsSection />)] : []),
          ...(ACCOUNT_DELETE_READY && getBackend()?.deleteAccount ? [linkRow('Delete my account…', `Everything in Samut’s cloud goes; this ${device} keeps its notes`, () => (setTyped(''), setAsk('account')))] : []),
        ]
  if (signedIn && sync.state === 'choose') account.unshift(viewRow('choose', 'different account', <div className="set-block"><AccountChoice /></div>))
  if (sync.notice) account.push(viewRow('notice', sync.notice, <p className="set-block set-sub" data-testid="sync-notice">{sync.notice}</p>))

  // ---- theme & fonts
  const swatches = <K extends string>(title: string, all: Record<K, { label: string; accent: string }>, cur: K, set: (k: K) => void) =>
    viewRow(
      title,
      `${title} ${(Object.values(all) as Array<{ label: string }>).map((a) => a.label).join(' ')}`,
      <div className="set-block">
        <span className="set-label">{title}</span>
        <div className="set-dots" role="radiogroup" aria-label={title}>
          {(Object.keys(all) as K[]).map((k) => (
            <button key={k} type="button" role="radio" aria-checked={cur === k} aria-label={all[k].label} className={`set-dot set-big${cur === k ? ' set-on' : ''}`} style={{ background: all[k].accent }} onClick={() => set(k)} />
          ))}
        </div>
      </div>,
    )
  const look: Row[] = [
    viewRow(
      'theme',
      'Theme Original Cute Minimal Midnight Paper Classic Muted Sage Blush Pink Ocean',
      <div className="set-block">
        <StylePicker value={style} onChange={(v) => patch({ uiStyle: v, cute: v === 'cute' })} paper={s.paperPalette} onPaper={(p) => patch({ paperPalette: p, uiStyle: 'paper', cute: false })} />
      </div>,
    ),
    segmentRow('Light or dark', ALWAYS_DARK.includes(style) ? 'Midnight is always dark' : undefined, [['light', 'Light'], ['dark', 'Dark'], ['system', 'System']], s.theme, (v) => patch({ theme: v as ThemePref })),
  ]
  if (style === 'original') look.push(swatches<AccentName>('Accent colour', ACCENTS, s.accent, (accent) => patch({ accent })))
  if (style === 'cute') look.push(swatches<CuteAccentName>('Cute colour', CUTE_ACCENTS, s.cuteAccent ?? 'pink', (cuteAccent) => patch({ cuteAccent })))
  const fontOpts = FONT_CHOICES.map((f) => [f.id, f.label] as [string, string])
  const fonts: Row[] = [
    menuRow('Heading font', 'Titles and headings', fontOpts, normalizeFont(s.headingFont ?? 'default'), (v) => patch({ headingFont: v as Settings['headingFont'] })),
    menuRow('Text font', 'Lists, buttons, menus and typed notes', fontOpts, normalizeFont(s.bodyFont ?? 'default'), (v) => patch({ bodyFont: v as Settings['bodyFont'] })),
  ]
  const calm = [
    toggleRow('Reduce transparency', 'Solid panels instead of frosted glass', s.reduceTransparency, (v) => patch({ reduceTransparency: v })),
    toggleRow('Reduce motion', `Pages and panels fade instead of moving. Also follows your ${device}'s setting`, s.reduceMotion, (v) => patch({ reduceMotion: v })),
  ]

  // ---- toolbar & bars
  const items = s.toolbar
  const allTools = Object.keys(TOOLBAR_ITEM_LABEL) as ToolbarItem[]
  const saveTools = (next: ToolbarItem[]) => patch({ toolbar: next })
  const swap = (i: number, j: number) => {
    const n = [...items]
    ;[n[i], n[j]] = [n[j], n[i]]
    saveTools(n)
  }
  const toolRow = (k: ToolbarItem, i: number): Row =>
    viewRow(
      `tool-${k}`,
      `${TOOLBAR_ITEM_LABEL[k]} tool`,
      <div className={`set-row${i < 0 ? ' set-off' : ''}`} data-testid="toolbar-setting-row">
        <span className="set-label set-grow">{TOOLBAR_ITEM_LABEL[k]}</span>
        {i >= 0 && (
          <>
            <button type="button" className="set-arrow" aria-label={`Move ${TOOLBAR_ITEM_LABEL[k]} up`} disabled={i === 0} onClick={() => swap(i, i - 1)}>
              <ArrowUp size={17} />
            </button>
            <button type="button" className="set-arrow" aria-label={`Move ${TOOLBAR_ITEM_LABEL[k]} down`} disabled={i === items.length - 1} onClick={() => swap(i, i + 1)}>
              <ArrowDown size={17} />
            </button>
          </>
        )}
        <PaperToggle label={`Show ${TOOLBAR_ITEM_LABEL[k]}`} on={i >= 0} onChange={(v) => (v ? saveTools([...items, k]) : items.length > 1 && saveTools(items.filter((x) => x !== k)))} />
      </div>,
    )
  const barGroups: Group[] = [
    {
      title: 'Toolbar',
      rows: [
        segmentRow('Toolbar position', `On this ${device}. You can also drag the toolbar's grip to any side.`, [['top', 'Top'], ['bottom', 'Bottom'], ['left', 'Left'], ['right', 'Right']], side, (v) => setSide(v as ToolbarSide)),
        ...(isAndroidApp && nativeEditorEnabled()
          ? []
          : [segmentRow('Phone toolbar size', 'Size of the top bar and tools in notes on phones', [['small', 'Small'], ['medium', 'Medium'], ['large', 'Large']], s.phoneUiSize ?? 'medium', (v) => patch({ phoneUiSize: v as PhoneUiSize }))]),
      ],
    },
    {
      title: 'Ink colours',
      footer: 'Tap a colour to change it, hold for more.',
      rows: [viewRow('pen', 'Pen colours ink', <PenColors kind="ink" title="Pen colours" changed={changed} />), viewRow('hl', 'Highlighter colours ink', <PenColors kind="highlighter" title="Highlighter colours" changed={changed} />)],
    },
    { title: 'Bar colours', footer: 'Auto icons turn dark over light backgrounds and light over dark ones, so they always show.', rows: bars.rows },
    { title: 'Tools', footer: 'The arrows change the order. Hidden tools can come back any time.', rows: [...items.map((k, i) => toolRow(k, i)), ...allTools.filter((k) => !items.includes(k)).map((k) => toolRow(k, -1))] },
  ]

  // ---- sidebar / menu
  const menuGroups: Group[] = [
    { title: 'Icons', rows: [linkRow('App icons', "Swap any icon for Samut's icons, an emoji or your own picture", () => go('icons'))] },
    {
      title: phone ? 'Show in the menu' : 'Show in the sidebar',
      footer: 'Hidden sections stay one search away; Notebooks, Today and Settings always show.',
      rows: NAV.filter((n) => !['/', '/documents', '/settings'].includes(n.to)).map((n) => toggleRow(n.label, undefined, !hidden.includes(n.to), (v) => show(n.to, v))),
    },
    ...(isAndroidApp ? [] : [{ title: 'Order', rows: [viewRow('order', 'order of the side menu', <NavCustomizer />)] }]),
  ]

  // ---- pencil & touch
  const snap = toggleRow('Snap to grid', 'Objects snap to a 24-point grid while dragging', s.snapToGrid, (v) => patch({ snapToGrid: v }))
  const touch: Row[] = [
    menuRow(`Fingers and ${pen}`, 'How fingers behave on the writing surface', [['pencil-write-finger-nav', `${pen} writes, finger navigates`], ['pencil-only', `${pen} only`], ['finger-draw', 'Finger draws too']], s.inputMode, (v) => patch({ inputMode: v as InputMode })),
    snap,
    ...(nativeEditorAvailable()
      ? [toggleRow('Native editor (beta)', "Documents open in Samut's own Android editor: smooth S Pen writing, scrolling and zoom", nativeEditorEnabled(), (v) => (setNativeEditorEnabled(v), changed()))]
      : []),
  ]
  const ink: Row[] = [
    toggleRow('Pressure sensitivity', `Uses ${pen} pressure`, s.pressure, (v) => patch({ pressure: v })),
    ...(isAndroidApp
      ? [
          segmentRow(`${pen} pressure`, 'Soft: a light hand gets bold lines. Firm: press harder for bold.', [['soft', 'Soft'], ['normal', 'Normal'], ['firm', 'Firm']], prefs.pencilPressure, (v) => setPref({ pencilPressure: v as DevicePrefs['pencilPressure'] })),
          toggleRow('Scratch to erase', 'Scribble over ink with a pen to erase it', prefs.scratch, (v) => setPref({ scratch: v })),
        ]
      : []),
  ]

  // ---- paper
  const deskRow = (key: 'deskLight' | 'deskDark') => {
    const dark = key === 'deskDark'
    const cur = prefs[key]
    const presets: Array<[string, string]> = dark
      ? [['', 'Theme'], ['#000000', 'Black'], ['#121217', 'Night'], ['#1f1c1a', 'Warm'], ['#161d2a', 'Navy'], ['#17211b', 'Forest']]
      : [['', 'Theme'], ['#f6f6f6', 'Mist'], ['#ffffff', 'White'], ['#f2efe9', 'Cream'], ['#fbeaf0', 'Blush'], ['#e8f0e9', 'Sage'], ['#e8eef7', 'Sky']]
    if (cur && !presets.some((p) => p[0] === cur)) presets.push([cur, `Custom ${cur}`])
    presets.push(['custom', 'Custom colour…'])
    return menuRow(dark ? 'Around the pages · dark theme' : 'Around the pages · light theme', dark ? 'Behind the pages while Samut is dark' : 'Behind the pages while Samut is light', presets, cur, (v) => (v === 'custom' ? setDesk(key) : setPref({ [key]: v })))
  }
  const paperGroups: Group[] = [
    {
      title: 'New pages',
      rows: [
        menuRow('Paper colour', 'For new boards', PAPER_COLORS.map((c) => [c.value, c.label]), s.defaultPaper.color, (v) => patch({ defaultPaper: { ...s.defaultPaper, color: v as PaperColor } })),
        menuRow('Paper pattern', undefined, PAPER_PATTERNS.map((c) => [c.value, c.label]), s.defaultPaper.pattern, (v) => patch({ defaultPaper: { ...s.defaultPaper, pattern: v as PaperPattern } })),
      ],
    },
    ...(isAndroidApp ? [{ title: 'Around the pages', rows: [deskRow('deskLight'), deskRow('deskDark')] }] : []),
  ]

  // ---- handwriting
  const def = defaultHandwritingId()
  const handRows: Row[] = [
    ...hands.map((h) => {
      const m = summary(h)
      const made = [m.english ? `English ${m.english}/${m.englishOf}` : '', m.thai ? `ไทย ${m.thai}/${m.thaiOf}` : '', m.numbers ? `123 ${m.numbers}/${m.numbersOf}` : ''].filter(Boolean).join(' · ')
      return linkRow(h.name, made || 'No letters yet', () => setGrid({ id: h.id }))
    }),
    linkRow('New handwriting', 'Write each letter once in a grid; typed text can then be written in your hand', () => setGrid({ id: null })),
    ...(hands.length ? [menuRow('Default in the Text tool', 'Used when the Text tool is set to My handwriting', [['', 'None'], ...hands.map((h) => [h.id, h.name] as [string, string])], def, (v) => (setDefaultHandwriting(v), changed()))] : []),
    // a plan's on iPad; nothing is limited while the plans aren't open (features/plan/offer.ts)
    ...(hands.length ? [buttonRow('Export as a font file (.ttf)', 'Pro · Install it, or use it in Word and Canva', 'Export…', () => (hands.length === 1 ? void exportFont(hands[0].id) : setFontPick(true)))] : []),
  ]

  // ---- sync & backup
  const left = sync.pending
  const card: { title: string; long: string; good: boolean; icon: ReactNode } = !signedIn
    ? folder.on
      ? { title: 'Syncing with your folder', long: `On this ${device} and in “${folder.name}”.`, good: true, icon: <RefreshCw size={22} /> }
      : { title: `Only on this ${device}`, long: 'Sign in below to have your notes on your other devices too.', good: true, icon: <Smartphone size={22} /> }
    : sync.state === 'syncing'
      ? { title: 'Syncing…', long: 'With your Samut account. You can go on working.', good: true, icon: <RefreshCw size={22} className="animate-spin" /> }
      : sync.state === 'offline'
        ? { title: 'Waiting for the internet', long: `Your changes are safe on this ${device} and go up when you're online.`, good: false, icon: <WifiOff size={22} /> }
        : sync.state === 'error'
          ? { title: "Couldn't sync", long: `${sync.error} Your notes are safe on this ${device}.`, good: false, icon: <CloudAlert size={22} /> }
          : sync.noRoom
            ? { title: 'Samut cloud is full', long: `New files stay on this ${device}, where they're safe. Free some space.`, good: false, icon: <CloudAlert size={22} /> }
            : left > 0
              ? { title: `${left} change${left === 1 ? '' : 's'} left to go up`, long: 'With your Samut account. It goes on by itself.', good: true, icon: <Cloud size={22} /> }
              : { title: 'Everything is synced', long: `On this ${device} and in your Samut account${ago ? ` · ${ago}` : ''}`, good: true, icon: <CloudCheck size={22} /> }
  const keepGroups: Group[] = [
    {
      rows: [
        viewRow(
          'sync-card',
          `${card.title} Sync now`,
          <div className="set-card" data-testid="sync-card">
            <span className={`set-card-icon${card.good ? '' : ' set-warn'}`}>{card.icon}</span>
            <span className="set-text">
              <span className="set-card-title">{card.title}</span>
              <span className="set-sub">{card.long}</span>
            </span>
            {signedIn && (
              <button type="button" className="set-pill set-act" onClick={() => void syncNow()}>
                Sync now
              </button>
            )}
          </div>,
        ),
      ],
    },
  ]
  const cap = sync.space?.cap ?? 0
  if (signedIn && cap > 0) {
    const used = sync.space?.used ?? 0
    const part = Math.min(1, used / cap)
    const gb = (n: number) => (n >= 1073741824 * 0.1 ? `${+(n / 1073741824).toFixed(1)} GB` : `${Math.ceil(n / 1048576)} MB`)
    const words = `Samut cloud: ${gb(used)} of ${gb(cap)} used${part >= 1 ? ' · full' : part >= 0.8 ? ' · almost full' : ''}`
    keepGroups[0].rows.push(
      viewRow('space', words, (
        <div className="set-block" data-testid="cloud-space">
          <span className="set-label">{words}</span>
          <div className="set-bar">
            <span className={part >= 0.8 ? 'set-warn' : ''} style={{ width: `${used ? Math.max(1, part * 100) : 0}%` }} />
          </div>
        </div>
      )),
    )
  }
  keepGroups.push({
    title: 'Notebooks are kept in',
    footer: `Notebooks are always saved on this ${device} first, also without internet.`,
    rows: [
      ...(folder.on ? [choiceRow('Your folder', folder.name, <RefreshCw size={20} />, true, () => {})] : []),
      ...(folder.on && (!signedIn || !notebooksInCloud())
        ? []
        : [signedIn && cap !== 0 ? choiceRow('Samut cloud', 'Also for the website', <BookOpen size={20} />, true, () => {}) : choiceRow(`Only this ${device}`, 'No syncing', <Smartphone size={20} />, true, () => {})]),
    ],
  })
  keepGroups.push({
    title: 'Tasks, planner, cards and focus history',
    rows: [
      signedIn
        ? choiceRow('Samut account', `Syncing by itself · ${email}`, <UserRound size={20} />, true, () => {})
        : buttonRow('Samut account', `Only on this ${device} now. Sign in to have them everywhere`, 'Sign in', signInNow),
      ...(signedIn && isAndroidApp
        ? [toggleRow('Keep syncing in the background', 'Shows a “Samut is syncing” notification while Samut is closed. Android limits this to about 6 hours a day. Changes always upload when you leave Samut.', backgroundSyncPreferred(), (v) => (setBackgroundSyncPreferred(v), keepSyncingInBackground(v), changed()))]
        : []),
    ],
  })

  const backupNow = async () => {
    if (!backup?.on) return toast('Choose where copies are kept first')
    toast('Backing up…')
    const n = await backupChanged(true)
    const missed = backupMissed()
    toast(missed ? `${missed} notebook${missed === 1 ? '' : 's'} couldn’t be backed up. Check the backup folder and the free space.` : n ? `Backed up ${n} notebook${n === 1 ? '' : 's'}` : 'Everything is already backed up', missed ? 'error' : 'success')
    changed()
  }
  const lastBackup = backup?.last ? `Backed up ${formatDistanceToNow(backup.last, { addSuffix: true })}` : 'Not backed up yet'
  const backupStatus = !backup?.on ? 'No backup folder' : backup.last ? lastBackup : 'On'
  const importFiles = () => nav('/documents?import=1')
  if (isAndroidApp)
    keepGroups.push({
      title: 'Backup',
      footer: 'Syncing keeps your devices the same, so something deleted goes everywhere. A backup is a separate copy, with older versions, that stays.',
      rows: [
        linkRow('Copies are kept in', undefined, () => go('storage'), backup?.on ? (backup.folder ?? 'A folder') : 'Off'),
        buttonRow('Back up now', lastBackup, 'Back up', () => void backupNow()),
        linkRow('Bring a notebook back from a copy', 'Pick it in your backup folder. It’s added, nothing is replaced', importFiles),
      ],
    })

  if (isAndroidApp) {
    const pick = async (on: boolean, another = false) => {
      const got = await chooseFolder('other', on, another).catch(() => false)
      if (on) toast(got ? 'Copying your notebooks. You can go on working.' : 'No folder chosen, so nothing changed')
      changed()
    }
    const status =
      folders.problem === 'folder'
        ? 'Samut can’t reach the folder. Choose it again.'
        : folders.phase === 'working'
          ? `Copying… ${folders.done} of ${folders.total}`
          : folders.phase === 'done'
            ? 'Everything is in the folder'
            : folders.out || folders.in
              ? `${folders.out} to go to the folder, ${folders.in} to come`
              : 'On'
    keepGroups.push({
      title: 'Sync folder',
      footer: 'Samut never deletes a file in the folder. What you delete in Samut is also deleted on your other devices that use the folder. Pick a folder that another app keeps the same on your devices; some cloud apps don’t let a folder be picked. An iPad that opens the same folder can read it.',
      rows: [
        toggleRow('Sync with a folder', folder.on ? folder.name : 'Your notebooks, kept in a folder you choose', folder.on, (v) => void pick(v)),
        ...(folder.name ? [buttonRow('Another folder', folder.name, 'Choose', () => void pick(true, true))] : []),
        ...(folder.on ? [buttonRow('In the folder', status, 'Check now', () => void fillFolders().then(checkFolders).catch(() => {}))] : []),
        ...(folder.on && signedIn
          ? [
              toggleRow('Keep notebooks out of your Samut account', 'Only once everything is in the folder', !notebooksInCloud(), (v) => {
                if (!v) return void (setNotebooksInCloud(true), changed())
                void checkFolders().then((r) => {
                  if (r.phase !== 'done') return toast('Not everything is in your folder yet. Try again when it is.', 'error')
                  setNotebooksInCloud(false)
                  changed()
                })
              }),
            ]
          : []),
      ],
    })
  }

  const doBackupAll = async () => {
    try {
      setBusy('Preparing backup…')
      const without = (await stillComing()).size
      const blob = await exportBackup((m) => setBusy(m))
      downloadBlob(blob, backupFileName(without))
      if (without) toast(`This backup is without ${without} file${without === 1 ? '' : 's'} still downloading. Back up again once they are here.`, 'error')
    } catch (e) {
      toast(`Backup failed: ${(e as Error).message}`, 'error')
    } finally {
      setBusy('')
    }
  }
  const restore = async () => {
    const [f] = await pickFile('.zip,application/zip')
    if (!f) return
    if (!(await confirmDialog({ title: 'Replace all data with this backup?', body: `Everything currently in Samut on this ${device} will be replaced.`, confirmLabel: 'Restore', danger: true }))) return
    try {
      setBusy('Restoring…')
      // Android's sync folder waits until it is switched on again: then what was restored stays
      const was = isAndroidApp ? await foldersOff(true) : []
      try {
        await importBackup(f)
        if (was.length) await forgetFolderNotes()
      } catch (e) {
        for (const slot of was) await chooseFolder(slot, true)
        throw e
      }
      await flushNotes()
      toast(was.length ? 'Backup restored. Your sync folder is off until you switch it on again.' : 'Backup restored', 'success')
      setTimeout(() => location.reload(), 600)
    } catch (e) {
      toast(`Restore failed: ${(e as Error).message}`, 'error')
    } finally {
      setBusy('')
    }
  }
  const storageGroups: Group[] = [
    ...(isAndroidApp
      ? [
          {
            title: 'Automatic backup',
            footer: 'A copy of every notebook is kept in the folder you pick: on this device, an SD card or a USB drive.',
            rows: [
              toggleRow('Back up to a folder', backup?.on ? (backup.folder ?? 'Folder chosen') : 'Off · turn on to choose a folder', !!backup?.on, (v) => {
                void (async () => {
                  if (v && !backup?.folder) {
                    if ((await OrbitNative.backupPick()).ok) void backupChanged()
                  } else {
                    await OrbitNative.backupSet({ on: v })
                    if (v) void backupChanged()
                  }
                  changed()
                })()
              }),
              menuRow('How often', 'Notebooks that changed since their last backup', [['close', 'When a notebook closes'], ['day', 'Once a day'], ['week', 'Once a week']], backupPlan(), (v) => (setBackupPlan(v), changed())),
              menuRow('Older copies kept', "Per notebook, in the backup folder's Versions", [['5', '5'], ['10', '10'], ['20', '20'], ['30', '30']], String(backup?.keep ?? 10), (v) => void OrbitNative.backupSet({ keep: +v }).then(changed)),
              buttonRow('Back up now', lastBackup, 'Back up now', () => void backupNow()),
              buttonRow('Change a backup folder', undefined, 'Change…', () => void OrbitNative.backupPick().then(changed)),
            ],
          },
        ]
      : []),
    {
      title: 'Everything in one file',
      rows: [buttonRow('Back up everything', busy || 'One .zip with all records plus your PDFs and pictures', 'Back up', () => !busy && void doBackupAll()), buttonRow('Restore from backup', `Replaces all data on this ${device}`, 'Restore…', () => !busy && void restore())],
    },
    { title: 'Bring files in', rows: [buttonRow('Import from Google Drive, OneDrive, Dropbox or this device', 'PDFs, Word, PowerPoint, pictures, Samut and Goodnotes files', 'Import…', importFiles)] },
  ]

  // ---- calendars
  const calRows: Row[] = !deviceCalendarsAvailable()
    ? [infoRow('Device calendars', 'In the Samut app')]
    : [
        toggleRow(`Show ${device} calendars`, cal.access === 'denied' ? `Allow Samut in the ${device}'s Settings › Apps › Samut › Permissions` : 'In the Planner and Today', cal.connected, (v) => void (v ? connectDeviceCalendars() : disconnectDeviceCalendars())),
      ]
  if (cal.connected)
    for (const acc of [...new Set(cal.calendars.map(accountOf))]) {
      calRows.push(toggleRow(acc, 'Account', cal.accounts.includes(acc), (v) => setAccountShown(acc, v)))
      if (cal.accounts.includes(acc))
        for (const c of cal.calendars.filter((x) => accountOf(x) === acc))
          calRows.push(
            viewRow(
              `cal-${c.id}`,
              c.title,
              <div className="set-row set-indent">
                <span className="set-cal-dot" style={{ background: c.color }} />
                <span className="set-label set-grow">
                  {c.title}
                  {!c.writable && <span className="set-sub"> · read-only</span>}
                </span>
                <PaperToggle label={c.title} on={!cal.hidden.includes(c.id)} onChange={(v) => setCalendarShown(c.id, v)} />
              </div>,
            ),
          )
    }

  // ---- reminders
  const reminders: Row[] = [
    toggleRow('Remind me of tasks with a time', "At the time they're due. Not for exams", taskRemindersOn(), (v) => (setTaskRemindersOn(v), changed())),
  ]

  // ---- privacy & data
  const dataGroups: Group[] = [
    {
      title: `On this ${device}`,
      rows: [infoRow('Storage', usage ? `${usage} used` : '—'), infoRow('Time zone', Intl.DateTimeFormat().resolvedOptions().timeZone), linkRow('Recycle Bin', 'Deleted notebooks, tasks and boards', () => nav('/trash'))],
    },
    ...(isAndroidApp
      ? [
          {
            title: 'Crash reports',
            rows: [
              toggleRow('Send crash reports automatically', 'What went wrong and on which screen — never your notes', crash.auto, (v) => void OrbitNative.crashInfo({ auto: v }).then(setCrash)),
              linkRow('See what was sent', crash.sent ? undefined : 'Nothing sent yet', () => setReport(crash.sent || 'Nothing has been sent.')),
              linkRow('Copy last report', crash.last ? undefined : 'No report yet', () => void (crash.last && navigator.clipboard?.writeText(crash.last).then(() => toast('Report copied')))),
            ],
          },
        ]
      : []),
    { title: 'Danger zone', rows: [buttonRow('Delete all data', `Removes everything from this ${device}. This can’t be undone.`, 'Delete…', () => (setTyped(''), setAsk('all')), true)] },
  ]

  const tester = isTester(sync.user)
  const about: Row[] = [
    ...(planVisible(admin, tryFree) ? [linkRow('Your plan', planName(tester, tryFree), () => setPlans(true))] : []),
    linkRow('Walkthrough', 'Samut shows you round: you tap the real buttons', openWalkList),
    linkRow("What's new", 'The latest changes, in a minute', () => openHelp('new')),
    linkRow('Quick tips', "The gestures you can't see, in a minute", () => openHelp('tips')),
    linkRow('Help and contact', 'Answers, and our email', () => open(`${SITE}/samut/#help`)),
    linkRow('Privacy', 'What Samut keeps, and where', () => open(`${SITE}/privacy.html`)),
    linkRow('Terms', 'The rules, in plain words', () => open(`${SITE}/terms.html`)),
    infoRow('Name', 'SamutNotes & Study Planner'),
    infoRow('Version', isAndroidApp ? 'Samut for Android' : 'Samut on the web'),
  ]

  // ---- the list
  const themeName = style === 'paper' ? `Paper${s.paperPalette ? ` · ${s.paperPalette[0].toUpperCase()}${s.paperPalette.slice(1)}` : ''}` : style[0].toUpperCase() + style.slice(1)
  const mode = s.theme === 'light' ? 'Light' : s.theme === 'dark' ? 'Dark' : 'System'
  const page = (id: string, title: string, hint: string, icon: ReactNode, tint: string, st: string, groups: Group[], parent?: string): Page => ({ id, title, hint, icon, tint, status: st, groups, parent })
  const pages: Array<[string | null, Page[]]> = [
    [null, [page('account', signedIn ? 'Account' : 'Sign in', 'Notebooks, PDFs, ink, tasks and settings on every device you sign in to', <UserRound size={18} />, rgb(91, 110, 225), signedIn ? email : 'Sync with your other devices', [{ rows: account }])]],
    [
      'Look',
      [
        page('appearance', 'Theme & fonts', "Your notes, notebooks and paper don't change with the theme", <Palette size={18} />, rgb(226, 98, 134), `${themeName} · ${mode}`, [{ title: 'Theme', rows: look }, { title: 'Fonts', rows: fonts }, { title: 'Comfort', rows: calm }]),
        page('bars', 'Toolbar & bars', "The notebook's toolbar, its tools and the bars' colours", <SlidersHorizontal size={18} />, rgb(84, 134, 178), `${items.length} tools`, barGroups),
        page('menu', phone ? 'Menu & icons' : 'Sidebar & icons', phone ? "What the menu shows, and Samut's icons" : "What the sidebar shows, and Samut's icons", <PanelLeft size={18} />, rgb(120, 124, 138), hidden.length ? `${hidden.length} hidden` : 'Everything shown', menuGroups),
        page('icons', 'App icons', 'Tap an icon to swap it', <Sparkles size={18} />, rgb(120, 124, 138), '', [{ rows: [viewRow('icons', 'icons', <AppIcons />)] }], 'menu'),
        page('pets', 'Pets', 'They wander around in every theme. Tap one, or drag it anywhere', <PawPrint size={18} />, rgb(214, 140, 70), s.pets?.length ? `${s.pets.length} out` : 'None out', [{ rows: [viewRow('pets', 'pets cats dogs goose penguin', <PetsGrid />)] }]),
      ],
    ],
    [
      'Notes',
      [
        page('pencil', `${pen} & touch`, `How the ${pen} and your fingers behave on a page`, <PencilLine size={18} />, rgb(236, 122, 60), s.inputMode === 'finger-draw' ? 'Finger draws' : s.inputMode === 'pencil-only' ? `${pen} only` : `${pen} writes`, [{ title: 'Touch', rows: touch }, { title: pen, rows: ink }]),
        page('paper', 'Paper & page', "New pages, and what's around them", <FileText size={18} />, rgb(72, 158, 128), PAPER_PATTERNS.find((p) => p.value === s.defaultPaper.pattern)?.label ?? '', paperGroups),
        page('handwriting', 'My handwriting', 'Type, and it comes out in your hand: Text tool › My handwriting', <Signature size={18} />, rgb(140, 98, 206), !hands.length ? 'Not made yet' : hands.length === 1 ? hands[0].name : `${hands.length} handwritings`, [{ rows: handRows, footer: 'It syncs and is backed up with your notes.' }]),
      ],
    ],
    [
      'Library',
      [
        page('keep', 'Sync & backup', 'Your notes on your other devices, and safe copies of them', <RefreshCw size={18} />, rgb(62, 146, 204), card.title.startsWith('Everything') ? 'Everything is synced' : card.title, isAndroidApp ? keepGroups : [...keepGroups, ...storageGroups]),
        ...(isAndroidApp ? [page('storage', 'Backup', `Copies on this ${device} and in your folders`, <HardDrive size={18} />, rgb(62, 146, 204), backupStatus, storageGroups, 'keep')] : []),
        page('calendars', 'Calendars', `Your ${device}'s calendars in the Planner and Today, where you can add and change events`, <CalendarDays size={18} />, rgb(214, 78, 78), cal.connected ? 'Connected' : 'Off', [{ rows: calRows }]),
        page('reminders', 'Reminders', 'A notification when a task is due', <Bell size={18} />, rgb(214, 140, 70), taskRemindersOn() ? 'On' : 'Off', [{ rows: reminders }]),
        page('data', 'Privacy & data', "What's stored, what's sent, and what's deleted", <Lock size={18} />, rgb(96, 104, 120), usage ? `${usage} used` : '', dataGroups),
      ],
    ],
    ['Samut', [page('about', 'About & help', 'Help and this version', <Sparkles size={18} />, rgb(196, 160, 60), '', [{ rows: about }])]],
  ]

  const sheets = (
    <>
      {bars.sheet}
      {desk && <ColorSheet title={desk === 'deskDark' ? 'Around the pages · dark theme' : 'Around the pages · light theme'} start={prefs[desk] || (desk === 'deskDark' ? '#121217' : '#f6f6f6')} onDone={(hex) => setPref({ [desk]: hex })} onClose={() => setDesk(null)} />}
      {grid && <HandwritingGrid id={grid.id} learn={grid.learn} onClose={() => setGrid(null)} />}
      <PaperSheet open={fontPick} onClose={() => setFontPick(false)} title="Which handwriting?" width={420}>
        <PaperGroup>
          {hands.map((h) => (
            <PaperRow key={h.id} label={h.name} onClick={() => void exportFont(h.id)} />
          ))}
        </PaperGroup>
      </PaperSheet>
      {plans && (
        <PlanSheet
          open
          onClose={() => setPlans(false)}
          tester={isTester(sync.user)}
          tryFree={tryFree}
          onTryFree={admin || isTester(sync.user) || tryFree ? (v) => (localStorage.setItem('samut-try-free', v ? '1' : ''), setTryFree(v)) : undefined}
        />
      )}
      <PaperSheet
        open={!!ask}
        onClose={() => setAsk(null)}
        title={ask === 'account' ? 'Delete your Samut account?' : 'Delete all data?'}
        width={440}
        testid="delete-sheet"
      >
        <div className="set-ask">
          <p>
            {ask === 'account'
              ? `Everything in Samut’s cloud for ${email} is deleted for good: notebooks, files, tasks and the account itself. What is on this ${device} stays here. Other devices stop syncing. A subscription is stopped in Google Play, not here: Google Play › your picture › Payments & subscriptions.`
              : 'This can’t be undone. Download a backup first if you might need anything.'}{' '}
            Type DELETE to confirm.
          </p>
          <input className="pp-field" value={typed} onChange={(e) => setTyped(e.target.value)} placeholder="DELETE" autoCapitalize="characters" aria-label="Type DELETE to confirm" data-autofocus />
          <PaperButton
            variant="danger"
            disabled={typed !== 'DELETE'}
            onClick={async () => {
              const what = ask
              setAsk(null)
              try {
                if (what === 'account') {
                  await deleteMyAccount()
                  toast(`Your account and everything in Samut’s cloud are deleted. This ${device} keeps its notes.`, 'success', { duration: 8000 })
                } else {
                  await deleteAllData()
                  location.reload()
                }
              } catch (e) {
                toast(`${what === 'account' ? 'The account couldn’t be deleted' : 'It couldn’t be deleted'}: ${(e as Error).message}`, 'error')
              }
            }}
          >
            {ask === 'account' ? 'Delete account' : 'Delete everything'}
          </PaperButton>
        </div>
      </PaperSheet>
      <PaperSheet open={report !== null} onClose={() => setReport(null)} title="Last crash report">
        <pre className="set-report">{report}</pre>
      </PaperSheet>
    </>
  )
  return { pages, sheets }
}
