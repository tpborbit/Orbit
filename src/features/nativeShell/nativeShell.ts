/*
 * The iPad app's native shell: the sidebar, Notebooks and Settings are drawn by the iPad itself (Swift), while
 * this web app stays underneath as the data and sync engine (the same code as Android and the web, so everything
 * keeps syncing). The web app sends the shell what to show ("shellState"); the shell sends back what the person
 * did ("shellCommand"). Screens that are not native yet are still the web pages, beside the native sidebar.
 */
import { useEffect } from 'react'
import { create } from 'zustand'
import { liveQuery } from 'dexie'
import { useNavigate } from 'react-router-dom'
import { db } from '../../db/db'
import type { DocFolder, OrbitDocument, Settings } from '../../db/types'
import { createTask, getDayBoard, getSettings, updateSettings, deleteDocument, duplicateDocument } from '../../db/repo'
import { ACCENTS, CUTE_ACCENTS, PAPER_PALETTES } from '../../lib/accent'
import { FONT_CHOICES } from '../../lib/fonts'
import { BREEDS } from '../pets/PetArt'
import { PAPER_COLORS, PAPER_PATTERNS } from '../../canvas/paper'
import { useToolbarSide, type ToolbarSide } from '../../canvas/toolbarPosition'
import { useOpenDocs } from '../docs/openDocs'
import { useFocus } from '../../stores/focus'
import { remaining } from '../../lib/timer'
import { createFolder, deleteFolder } from '../folders/folders'
import { OrbitNative, isIosApp } from '../../native'
import { ensureCopied } from '../../pdf/nativePdf'
import { nativeEditorAvailable, nativeEditorEnabled, setNativeEditorEnabled } from '../nativeEditor/nativeEditor'
import { deleteAllData, exportBackup, importBackup } from '../../lib/backup'
import { newId, nowIso, toDateKey } from '../../lib/util'

/** the shell is on (the web app hides its own sidebar and leaves room for the native one) */
export const useNativeShell = create<{ active: boolean; width: number; native: boolean }>(() => ({ active: false, width: 0, native: false }))

const SHELL_OFF_KEY = 'orbit-native-shell-off'
export function nativeShellAvailable() {
  return isIosApp && nativeEditorAvailable()
}
export function nativeShellEnabled() {
  try {
    return nativeShellAvailable() && localStorage.getItem(SHELL_OFF_KEY) !== '1'
  } catch {
    return false
  }
}
export function setNativeShellEnabled(on: boolean) {
  try {
    if (on) localStorage.removeItem(SHELL_OFF_KEY)
    else localStorage.setItem(SHELL_OFF_KEY, '1')
  } catch {
    /* ignore */
  }
  location.reload()
}

/** the look of the app right now, read from the CSS the themes set (so every theme and colour carries over);
 * each colour is resolved by the browser (rgb() / color(srgb …)), never sent as var() or color-mix() */
let probe: HTMLDivElement | null = null
function themeTokens() {
  if (!probe) {
    probe = document.createElement('div')
    probe.style.cssText = 'position:absolute;width:0;height:0;overflow:hidden;pointer-events:none'
    document.body.appendChild(probe)
  }
  const c = (k: string) => {
    probe!.style.color = `var(${k})`
    return getComputedStyle(probe!).color
  }
  const el = document.documentElement
  return {
    dark: el.classList.contains('dark'),
    style: el.dataset.uiStyle ?? 'original',
    paper: el.dataset.paper ?? '',
    bg: c('--bg'),
    text: c('--text'),
    text2: c('--text-2'),
    text3: c('--text-3'),
    panel: c('--glass-solid'),
    separator: c('--separator'),
    hover: c('--hover'),
    accent: c('--accent'),
    onAccent: c('--on-accent'),
    accentText: c('--accent-text'),
    accentSoft: c('--accent-soft'),
    paperDark: el.dataset.paper ? c('--paper-dark') : '',
    paperMid: el.dataset.paper ? c('--paper-mid') : '',
    paperLight: el.dataset.paper ? c('--paper-light') : '',
    paperSand: el.dataset.paper ? c('--paper-sand') : '',
    serif: el.classList.contains('ui-paper'),
    rounded: el.classList.contains('cute'),
    reduceMotion: el.classList.contains('reduce-motion'),
    reduceTransparency: el.classList.contains('reduce-transparency'),
  }
}

function docSummary(d: OrbitDocument) {
  const p = d.pages[0]
  const at = d.lastPageId ? d.pages.findIndex((x) => x.id === d.lastPageId) : -1
  return {
    id: d.id,
    title: d.title,
    kind: d.kind,
    folderId: d.folderId ?? '',
    favorite: !!d.favorite,
    updatedAt: d.updatedAt,
    pages: d.pages.length,
    page: at >= 0 ? at + 1 : 1,
    paper: d.paper,
    planner: !!d.isPlanner,
    first: p
      ? {
          kind: p.source.kind,
          fileId: p.source.kind === 'pdf' ? (p.source.fileId ?? d.fileId ?? '') : '',
          index: p.source.kind === 'pdf' ? p.source.index : 0,
          template: p.source.kind === 'template' ? p.source.template : '',
          w: p.width,
          h: p.height,
        }
      : null,
  }
}

function settingsSummary(s: Settings) {
  return {
    uiStyle: s.uiStyle ?? (s.cute ? 'cute' : 'original'),
    paperPalette: s.paperPalette ?? '',
    theme: s.theme,
    accent: s.accent,
    cuteAccent: s.cuteAccent ?? 'pink',
    headingFont: s.headingFont ?? 'default',
    bodyFont: s.bodyFont ?? 'default',
    pets: s.pets ?? [],
    reduceMotion: s.reduceMotion,
    reduceTransparency: s.reduceTransparency,
    inputMode: s.inputMode,
    pressure: s.pressure,
    snapToGrid: s.snapToGrid,
    paperColor: s.defaultPaper.color,
    paperPattern: s.defaultPaper.pattern,
    phoneUiSize: s.phoneUiSize ?? 'medium',
    nativeEditor: nativeEditorEnabled(),
    toolbarSide: useToolbarSide.getState().side,
  }
}

const OPTIONS = {
  accents: Object.entries(ACCENTS).map(([k, a]) => ({ k, label: a.label, color: a.accent })),
  cute: Object.entries(CUTE_ACCENTS).map(([k, a]) => ({ k, label: a.label, color: a.accent })),
  paper: [{ k: '', label: 'Classic', dark: '#b5532d', mid: '#e8dcc8', light: '#f4efe4', sand: '#d9c7a7' }, ...Object.entries(PAPER_PALETTES).map(([k, p]) => ({ k, label: p.label, dark: p.dark, mid: p.mid, light: p.light, sand: p.sand }))],
  fonts: FONT_CHOICES.map((f) => ({ k: f.id, label: f.label })),
  pets: BREEDS.map((b) => ({ k: b.id, label: b.label, species: b.species })),
  paperColors: PAPER_COLORS.map((c) => ({ k: c.value, label: c.label })),
  paperPatterns: PAPER_PATTERNS.map((c) => ({ k: c.value, label: c.label })),
}

const b64 = (blob: Blob) =>
  new Promise<string>((res, rej) => {
    const r = new FileReader()
    r.onload = () => res(String(r.result).split(',')[1] ?? '')
    r.onerror = () => rej(r.error)
    r.readAsDataURL(blob)
  })

/** mounted once in the app: starts the native shell on the iPad and keeps it up to date */
export function useNativeShellBridge() {
  const nav = useNavigate()
  useEffect(() => {
    if (!nativeShellEnabled()) return
    let docs: OrbitDocument[] = []
    let folders: DocFolder[] = []
    let settings: Settings | null = null
    let storage = 0
    let pending = 0
    let started = false
    const push = () => {
      cancelAnimationFrame(pending)
      pending = requestAnimationFrame(() => {
        if (!settings) return
        const timer = useFocus.getState().timer
        const state = {
          theme: themeTokens(),
          route: location.hash.replace(/^#/, '').split('?')[0] || '/',
          docs: docs.map(docSummary),
          folders: folders.map((f) => ({ id: f.id, name: f.name, color: f.color, parentId: f.parentId ?? '' })),
          open: useOpenDocs.getState().ids,
          focus: {
            status: timer.status,
            mode: timer.mode,
            leftMs: remaining(timer, Date.now()),
            at: Date.now(),
          },
          settings: settingsSummary(settings),
          options: OPTIONS,
          storage,
          timeZone: Intl.DateTimeFormat().resolvedOptions().timeZone,
          nativeEditorAvailable: nativeEditorAvailable(),
        }
        const json = JSON.stringify(state)
        if (!started) {
          started = true
          void OrbitNative.shellStart({ json })
        } else void OrbitNative.shellState({ json })
      })
    }
    const subs = [
      liveQuery(() => db.documents.toArray()).subscribe((d) => ((docs = d), push())),
      liveQuery(() => db.folders.toArray()).subscribe((f) => ((folders = f), push())),
      liveQuery(() => getSettings()).subscribe((s) => ((settings = s), push())),
    ]
    const unOpen = useOpenDocs.subscribe(push)
    const unSide = useToolbarSide.subscribe(push)
    let lastStatus = ''
    const unFocus = useFocus.subscribe((s) => {
      // the shell runs its own clock; only changes of state are sent
      const k = `${s.timer.status}|${s.timer.mode}|${s.timer.plannedMs}|${s.timer.accumulatedMs}|${s.timer.segmentStartedAt ?? ''}`
      if (k !== lastStatus) ((lastStatus = k), push())
    })
    // the theme can change without a settings change (system light/dark)
    const mo = new MutationObserver(push)
    mo.observe(document.documentElement, { attributes: true, attributeFilter: ['class', 'data-paper', 'style', 'data-ui-style'] })
    const onHash = () => push()
    window.addEventListener('hashchange', onHash)
    navigator.storage?.estimate?.().then((e) => ((storage = e.usage ?? 0), push()))

    const run = async (c: Record<string, unknown>) => {
      const s = (k: string) => String(c[k] ?? '')
      switch (c.cmd) {
        case 'layout':
          useNativeShell.setState({ active: !!c.active, width: Number(c.width) || 0, native: !!c.native })
          break
        case 'nav':
          nav(s('to') || '/')
          break
        case 'openDoc':
          nav(`/doc/${s('id')}${c.pageId ? `?pageId=${s('pageId')}` : ''}`)
          break
        case 'todayCanvas':
          nav(`/board/${(await getDayBoard(toDateKey())).id}`)
          break
        case 'addToday':
          if (s('title').trim()) await createTask({ title: s('title').trim(), dueDate: toDateKey() })
          break
        case 'import':
          nav('/documents?import=1')
          break
        case 'newNotebook': {
          const now = nowIso()
          const w = 595
          const h = 842
          const doc: OrbitDocument = {
            id: newId(),
            title: s('title').trim() || 'Untitled notebook',
            kind: 'notebook',
            pages: Array.from({ length: Math.max(1, Math.min(200, Number(c.count) || 10)) }, () => ({ id: newId(), source: { kind: 'template' as const, template: (s('template') || 'lined') as 'lined' }, width: w, height: h, rotation: 0 })),
            favorite: false,
            paper: (settings?.defaultPaper.color ?? 'white') as OrbitDocument['paper'],
            isPlanner: false,
            folderId: s('folderId') || undefined,
            createdAt: now,
            updatedAt: now,
          }
          await db.documents.add(doc)
          nav(`/doc/${doc.id}`)
          break
        }
        case 'renameDoc':
          await db.documents.update(s('id'), { title: s('title').trim() || 'Untitled', updatedAt: nowIso() })
          break
        case 'favoriteDoc':
          await db.documents.update(s('id'), { favorite: !!c.on, updatedAt: nowIso() })
          break
        case 'moveDoc':
          await db.documents.update(s('id'), { folderId: s('folderId') || undefined, updatedAt: nowIso() })
          break
        case 'duplicateDoc': {
          const d = await db.documents.get(s('id'))
          if (d) await duplicateDocument(d)
          break
        }
        case 'deleteDoc': {
          const d = await db.documents.get(s('id'))
          if (d) await deleteDocument(d)
          useOpenDocs.getState().close(s('id'))
          break
        }
        case 'newWindow':
          void OrbitNative.openWindow({ docId: s('id') })
          break
        case 'newFolder':
          await createFolder(s('name').trim() || 'New folder', s('parentId') || undefined, s('color') || undefined)
          break
        case 'renameFolder':
          await db.folders.update(s('id'), { name: s('name').trim() || 'Folder', updatedAt: nowIso() })
          break
        case 'folderColor':
          await db.folders.update(s('id'), { color: s('color'), updatedAt: nowIso() })
          break
        case 'deleteFolder': {
          const f = await db.folders.get(s('id'))
          if (f) await deleteFolder(f)
          break
        }
        case 'closeOpen':
          useOpenDocs.getState().close(s('id'))
          break
        case 'settings': {
          const patch = (c.patch ?? {}) as Record<string, unknown>
          const allowed = ['uiStyle', 'cute', 'paperPalette', 'theme', 'accent', 'cuteAccent', 'headingFont', 'bodyFont', 'pets', 'reduceMotion', 'reduceTransparency', 'inputMode', 'pressure', 'snapToGrid', 'phoneUiSize']
          const out: Record<string, unknown> = {}
          for (const k of allowed) if (k in patch) out[k] = patch[k] === '' ? undefined : patch[k]
          if (out.uiStyle) out.cute = out.uiStyle === 'cute'
          if ('paperColor' in patch || 'paperPattern' in patch) {
            const cur = (await getSettings()).defaultPaper
            out.defaultPaper = { ...cur, ...(patch.paperColor ? { color: patch.paperColor } : {}), ...(patch.paperPattern ? { pattern: patch.paperPattern } : {}) }
          }
          if (Object.keys(out).length) await updateSettings(out as Partial<Settings>)
          if ('toolbarSide' in patch) useToolbarSide.getState().setSide(String(patch.toolbarSide) as ToolbarSide)
          if ('nativeEditor' in patch) setNativeEditorEnabled(!!patch.nativeEditor)
          break
        }
        case 'ensureFile':
          await ensureCopied(s('fileId')).catch(() => undefined)
          void OrbitNative.shellReply({ json: JSON.stringify({ kind: 'fileReady', fileId: s('fileId') }) })
          break
        case 'focus': {
          const f = useFocus.getState()
          if (c.action === 'pause') f.pause()
          else if (c.action === 'resume') f.resume()
          else nav('/focus')
          break
        }
        case 'backup': {
          const blob = await exportBackup()
          void OrbitNative.shellReply({ json: JSON.stringify({ kind: 'file', name: `orbit-backup-${toDateKey()}.zip`, data: await b64(blob) }) })
          break
        }
        case 'restore': {
          const bin = Uint8Array.from(atob(s('data')), (x) => x.charCodeAt(0))
          await importBackup(new File([bin], 'backup.zip', { type: 'application/zip' }))
          location.reload()
          break
        }
        case 'deleteAll':
          await deleteAllData()
          location.reload()
          break
        case 'webSettings':
          nav(`/settings${c.section ? `?section=${s('section')}` : ''}`)
          break
        case 'shellOff':
          setNativeShellEnabled(false)
          break
      }
    }
    const h = OrbitNative.addListener('shellCommand', (d) => {
      try {
        void run(JSON.parse(d.json)).catch((e) => console.warn('shell command', e))
      } catch {
        /* ignore */
      }
    })
    return () => {
      subs.forEach((x) => x.unsubscribe())
      unOpen()
      unSide()
      unFocus()
      mo.disconnect()
      window.removeEventListener('hashchange', onHash)
      void h.then((x) => x.remove())
    }
  }, [nav])
}
