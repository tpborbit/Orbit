import { nativeGate, setGate } from '../features/nativeShell/nativeGate'
import { AuthGate } from '../sync/AuthGate'
import { applyPhoneUiSize, cachedPhoneUiSize } from '../lib/util'
import { ApprovePage } from '../sync/Access'
import { initCloud } from '../sync/auth'
import { noteRoute } from '../lib/backTarget'
import { Pets } from '../features/pets/Pets'
import { NativePets } from '../features/pets/NativePets'
import { NativeStudy } from '../features/study/NativeStudy'
import { isIosApp } from '../native'
import { Component, lazy, Suspense, useEffect, useState, type ReactNode } from 'react'
import { HashRouter, Route, Routes, useLocation } from 'react-router-dom'
import { AppShell } from './AppShell'
import { MenuHost, listenForBack } from './paper'
import { FocusKeeper } from '../features/focusRooms/FocusKeeper'
import { ConfirmHost, GlassButton, GlassToastHost, toast } from '../components/glass'
import { handleOpenedFiles, initNative, isNativeApp } from '../native'
import { LookUpHost } from '../features/lookup/LookUp'
import { TaskDialogHost } from '../features/tasks/TaskDialog'
import { ensureSeeded, getSettings } from '../db/repo'
import { useApplyTheme, useSettings } from '../stores/settings'
import { startFocusTicker, useFocus } from '../stores/focus'
import { watchForWidgets } from '../stores/widgetsFirst'
import { HomePage } from '../pages/HomePage'

const WorkspacePage = lazy(() => import('../pages/WorkspacePage').then((m) => ({ default: m.WorkspacePage })))
const BoardPage = lazy(() => import('../pages/BoardPage').then((m) => ({ default: m.BoardPage })))
import { ImportTargetDialog } from '../features/share/ImportTargetDialog'
import { CardsImportDialog } from '../features/cards/CardsImportDialog'
const SharedPage = lazy(() => import('../features/share/SharedPage').then((m) => ({ default: m.SharedPage })))
const DocumentsPage = lazy(() => import('../pages/DocumentsPage').then((m) => ({ default: m.DocumentsPage })))
const DocumentPage = lazy(() => import('../pages/DocumentPage').then((m) => ({ default: m.DocumentPage })))
const PlannerPage = lazy(() => import('../pages/PlannerPage').then((m) => ({ default: m.PlannerPage })))
const TasksPage = lazy(() => import('../pages/TasksPage').then((m) => ({ default: m.TasksPage })))
const ProjectsPage = lazy(() => import('../pages/ProjectsPage').then((m) => ({ default: m.ProjectsPage })))
const ProjectDetailPage = lazy(() => import('../pages/ProjectsPage').then((m) => ({ default: m.ProjectDetailPage })))
const FocusPage = lazy(() => import('../pages/FocusPage').then((m) => ({ default: m.FocusPage })))
const StudyPage = lazy(() => import('../pages/StudyPage').then((m) => ({ default: m.StudyPage })))
const AnalyticsPage = lazy(() => import('../pages/AnalyticsPage').then((m) => ({ default: m.AnalyticsPage })))
const TrashPage = lazy(() => import('../pages/TrashPage').then((m) => ({ default: m.TrashPage })))
const VersionsPage = lazy(() => import('../pages/VersionsPage').then((m) => ({ default: m.VersionsPage })))
const SettingsPage = lazy(() => import('../pages/SettingsPage').then((m) => ({ default: m.SettingsPage })))

// Android: the back button closes what's open first
listenForBack()

class ErrorBoundary extends Component<{ children: ReactNode }, { error: Error | null }> {
  state = { error: null as Error | null }
  static getDerivedStateFromError(error: Error) {
    return { error }
  }
  render() {
    if (!this.state.error) return this.props.children
    return (
      <div className="flex h-full flex-col items-center justify-center gap-4 p-6 text-center">
        <div className="text-[19px] font-semibold">Something went wrong on this screen.</div>
        <div className="max-w-md text-[14px] text-[var(--text-2)]">
          Your saved work is stored on this device and is not affected. Error: {this.state.error.message}
        </div>
        <GlassButton variant="primary" onClick={() => location.reload()}>
          Reload Samut
        </GlassButton>
      </div>
    )
  }
}

function Boot({ children }: { children: ReactNode }) {
  const [ready, setReady] = useState(false)
  const [err, setErr] = useState<string | null>(null)
  useEffect(() => {
    ;(async () => {
      try {
        await ensureSeeded()
        // Ask the browser to keep IndexedDB data even under storage pressure (Orbit opens without waiting for the answer).
        void navigator.storage?.persist?.().catch(() => false)
        const s = await getSettings()
        useFocus.getState().applyPrefs(s.focus)
        // (pressed on a Home Screen widget meanwhile: that comes first)
        if (isIosApp) watchForWidgets()
        startFocusTicker()
        setReady(true)
        initCloud() // cloud sync (no-op until signed in / configured)
        // Recycle Bin: remove what has been there for 30 days (now and every few hours)
        void import('../db/trash').then((t) => {
          void t.purgeExpired().catch(() => {})
          setInterval(() => void t.purgeExpired().catch(() => {}), 6 * 3600_000)
        })
        if (isNativeApp) {
          handleOpenedFiles((f) => void import('../features/share/SharedPage').then((m) => m.openSharedFile(f)))
          window.addEventListener('orbit:open-failed', (e) => toast((e as CustomEvent<string | undefined>).detail ?? 'Couldn’t open that file. Try importing it from Notebooks.', 'error'))
          void initNative().catch((e) => toast(e instanceof Error ? e.message : String(e), 'error'))
        }
      } catch (e) {
        setErr(e instanceof Error ? e.message : String(e))
      }
    })()
  }, [])
  // iPad: the native start screen shows meanwhile (and says what went wrong)
  useEffect(() => {
    if (err) setGate({ kind: 'error', error: `Samut could not open its local database. (${err})` })
  }, [err])
  if (nativeGate && (err || !ready)) return null
  if (err)
    return (
      <div className="flex h-full flex-col items-center justify-center gap-3 p-6 text-center">
        <div className="text-[19px] font-semibold">Samut could not open its local database.</div>
        <div className="max-w-md text-[14px] text-[var(--text-2)]">
          This can happen in private browsing or if site storage is blocked. ({err})
        </div>
      </div>
    )
  if (!ready) return <div className="flex h-full items-center justify-center text-[var(--text-2)]">Loading Samut…</div>
  return <>{children}</>
}

// first frame: the size this device used last time (settings load a moment later)
document.documentElement.dataset.phoneUi = cachedPhoneUiSize()

function ThemeSync() {
  useApplyTheme()
  const s = useSettings()
  useEffect(() => {
    useFocus.getState().applyPrefs(s.focus)
  }, [s.focus])
  useEffect(() => {
    applyPhoneUiSize(s.phoneUiSize ?? 'medium')
  }, [s.phoneUiSize])
  return null
}

/** Error boundary that resets when you navigate to another screen. */
function RoutedBoundary({ children }: { children: ReactNode }) {
  const loc = useLocation()
  useEffect(() => noteRoute(loc.pathname, loc.search), [loc.pathname, loc.search])
  return <ErrorBoundary key={loc.pathname}>{children}</ErrorBoundary>
}

const Fallback = () => <div className="flex h-full items-center justify-center text-[var(--text-2)]">Loading…</div>

export function App() {
  return (
    <HashRouter>
      <ThemeSync />
      <Boot>
        <AuthGate>
        <AppShell>
          <RoutedBoundary>
            <Suspense fallback={<Fallback />}>
              <Routes>
                <Route path="/" element={<HomePage />} />
                <Route path="/workspace" element={<WorkspacePage />} />
                <Route path="/board/:id" element={<BoardPage />} />
                <Route path="/planner" element={<PlannerPage />} />
                <Route path="/tasks" element={<TasksPage />} />
                <Route path="/projects" element={<ProjectsPage />} />
                <Route path="/projects/:id" element={<ProjectDetailPage />} />
                <Route path="/focus" element={<FocusPage />} />
                <Route path="/study" element={<StudyPage />} />
                <Route path="/documents" element={<DocumentsPage />} />
                <Route path="/trash" element={<TrashPage />} />
                <Route path="/versions" element={<VersionsPage />} />
                <Route path="/doc/:id" element={<DocumentPage />} />
                <Route path="/analytics" element={<AnalyticsPage />} />
                <Route path="/settings" element={<SettingsPage />} />
                <Route path="/approve" element={<ApprovePage />} />
                <Route path="/shared" element={<SharedPage />} />
                <Route path="*" element={<HomePage />} />
              </Routes>
            </Suspense>
          </RoutedBoundary>
        </AppShell>
        <TaskDialogHost />
        <ImportTargetDialog />
        <CardsImportDialog />
        </AuthGate>
      </Boot>
      <ConfirmHost />
      <MenuHost />
      <FocusKeeper />
      <LookUpHost />
      <GlassToastHost />
      {isIosApp ? <NativePets /> : <Pets />}
      {isIosApp && <NativeStudy />}
    </HashRouter>
  )
}
