// Min/max/push without spreading: `Math.min(...xs)` and `push(...xs)` pass every item as an argument and overflow
// the call stack ("Maximum call stack size exceeded") once a stroke or lasso has tens of thousands of points.
export function minOf(xs: readonly number[]): number {
  let m = Infinity
  for (const x of xs) if (x < m) m = x
  return m
}
export function maxOf(xs: readonly number[]): number {
  let m = -Infinity
  for (const x of xs) if (x > m) m = x
  return m
}
export function pushAll<T>(to: T[], items: readonly T[]): T[] {
  for (const x of items) to.push(x)
  return to
}
