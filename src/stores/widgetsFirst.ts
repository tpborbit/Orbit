/**
 * iPad: buttons may have been pressed on the Home Screen widgets while Orbit was away (a Pause an hour ago). Until they
 * are carried out (features/nativeShell/widgets.ts), nothing here may decide what happened meanwhile: the clock
 * doesn't end a session that ran out long ago, and missed study tasks aren't moved.
 */
let until = 0
let timer: ReturnType<typeof setTimeout> | undefined
const after = new Set<() => void>()

export const waitingForWidgets = () => Date.now() < until

/** the iPad hands them over (or says there are none) within a moment; if it never does, on we go */
export function expectWidgets(ms: number) {
  clearTimeout(timer)
  until = Date.now() + ms
  if (Number.isFinite(ms)) timer = setTimeout(widgetsDone, ms)
}

export function widgetsDone() {
  clearTimeout(timer)
  until = 0
  for (const f of [...after]) f()
}

export function onWidgetsDone(f: () => void): () => void {
  after.add(f)
  return () => void after.delete(f)
}

/** once at start, on the iPad only */
export function watchForWidgets() {
  expectWidgets(10_000)
  document.addEventListener('visibilitychange', () => expectWidgets(document.visibilityState === 'hidden' ? Infinity : 3000))
}
