/* Orbit's own copy of perfect-freehand 1.2.3's getStrokeOutlinePoints (MIT, Steve Ruiz), kept line-for-line with
 * the iPad's Swift port (native/orbit-ink/Sources/OrbitInk/PerfectFreehand.swift), with two changes made on both:
 *  - the first and last few pressures take the value of the line just inside them (evenEnds), so the round
 *    ends are exactly as wide as the line: a hard touch-down left a knob, a lift left a blob;
 *  - the points near both ends are always kept (thick pens used to skip them, leaving a neck behind the start). */
import type { StrokePoint } from 'perfect-freehand'

type V = [number, number]
const fixedPI = Math.PI + 0.0001
const startCapSegments = 13
const endCapSegments = 29
const cornerCapSegments = 13
const endNoiseThreshold = 3
const rateOfPressureChange = 0.275
const minRadius = 0.01

const add = (a: V, b: V): V => [a[0] + b[0], a[1] + b[1]]
const sub = (a: V, b: V): V => [a[0] - b[0], a[1] - b[1]]
const mul = (a: V, n: number): V => [a[0] * n, a[1] * n]
const neg = (a: V): V => [-a[0], -a[1]]
const per = (a: V): V => [a[1], -a[0]]
const dpr = (a: V, b: V) => a[0] * b[0] + a[1] * b[1]
const uni = (a: V): V => { const l = Math.hypot(a[0], a[1]); return [a[0] / l, a[1] / l] }
const dist2 = (a: V, b: V) => { const dx = a[0] - b[0], dy = a[1] - b[1]; return dx * dx + dy * dy }
const lrp = (a: V, b: V, t: number): V => add(a, mul(sub(b, a), t))
const prj = (a: V, b: V, c: number): V => add(a, mul(b, c))
function rotAround(a: V, c: V, r: number): V {
  const s = Math.sin(r), co = Math.cos(r)
  const px = a[0] - c[0], py = a[1] - c[1]
  return [px * co - py * s + c[0], px * s + py * co + c[1]]
}
function simulatePressure(prev: number, distance: number, size: number) {
  const sp = Math.min(1, distance / size)
  const rp = Math.min(1, 1 - sp)
  return Math.min(1, prev + (rp - prev) * (sp * rateOfPressureChange))
}
const radius = (size: number, thinning: number, pressure: number) => size * (0.5 - thinning * (0.5 - pressure))

/** the first and last few pressures take the value of the line just inside them (no knob, no end blob) */
export function evenEnds(p: number[]) {
  const n = p.length
  const k = Math.min(4, Math.floor((n - 1) / 3))
  if (k < 1) return
  const lo = p.slice(k, Math.min(n, 2 * k)), hi = p.slice(Math.max(0, n - 2 * k), n - k)
  const a = lo.reduce((s, x) => s + x, 0) / lo.length
  const b = hi.reduce((s, x) => s + x, 0) / hi.length
  for (let i = 0; i < k; i++) { p[i] = a; p[n - 1 - i] = b }
}

function dot(center: V, r: number): V[] {
  const offset = add(center, [1, 1])
  const start = prj(center, uni(per(sub(center, offset))), -r)
  const out: V[] = []
  const step = 1 / startCapSegments
  for (let t = step; t <= 1; t += step) out.push(rotAround(start, center, fixedPI * 2 * t))
  return out
}

export interface OutlineOptions { size: number; thinning: number; smoothing: number; simulate: boolean; taperStart: number; taperEnd: number; last: boolean }

export function outline(points: StrokePoint[], o: OutlineOptions): V[] {
  const size = o.size
  if (!points.length || size <= 0) return []
  const startEase = (t: number) => t * (2 - t)
  const endEase = (t: number) => { const u = t - 1; return u * u * u + 1 }
  const totalLength = points[points.length - 1].runningLength
  const { taperStart, taperEnd } = o
  const minDistance = (size * o.smoothing) ** 2
  const leftPts: V[] = [], rightPts: V[] = []
  let prevPressure = points[0].pressure
  for (const p of points.slice(0, 10)) {
    let pr = p.pressure
    if (o.simulate) pr = simulatePressure(prevPressure, p.distance, size)
    prevPressure = (prevPressure + pr) / 2
  }
  const pres: number[] = []
  let pp = prevPressure
  for (const p of points) {
    const pr = o.simulate ? simulatePressure(pp, p.distance, size) : p.pressure
    pres.push(pr)
    pp = pr
  }
  evenEnds(pres)
  let r = radius(size, o.thinning, pres[points.length - 1])
  let firstRadius: number | undefined
  let prevVector = points[0].vector as V
  let prevLeft = points[0].point as V
  let prevRight = prevLeft
  let tempLeft = prevLeft
  let tempRight = prevRight
  let prevSharp = false

  for (let i = 0; i < points.length; i++) {
    const pressure = pres[i]
    const point = points[i].point as V
    const vector = points[i].vector as V
    const running = points[i].runningLength
    const isLast = i === points.length - 1
    if (!isLast && totalLength - running < endNoiseThreshold) continue
    r = o.thinning !== 0 ? radius(size, o.thinning, pressure) : size / 2
    if (firstRadius === undefined) firstRadius = r
    const ts = running < taperStart ? startEase(running / taperStart) : 1
    const te = totalLength - running < taperEnd ? endEase((totalLength - running) / taperEnd) : 1
    r = Math.max(minRadius, r * Math.min(ts, te))

    const nextVector = (!isLast ? points[i + 1] : points[i]).vector as V
    const nextDpr = !isLast ? dpr(vector, nextVector) : 1
    const prevDpr = dpr(vector, prevVector)
    const isSharp = prevDpr < 0 && !prevSharp
    const isNextSharp = nextDpr < 0
    if (isSharp || isNextSharp) {
      const off = mul(per(prevVector), r)
      const step = 1 / cornerCapSegments
      for (let t = 0; t <= 1; t += step) {
        tempLeft = rotAround(sub(point, off), point, fixedPI * t)
        leftPts.push(tempLeft)
        tempRight = rotAround(add(point, off), point, fixedPI * -t)
        rightPts.push(tempRight)
      }
      prevLeft = tempLeft
      prevRight = tempRight
      if (isNextSharp) prevSharp = true
      continue
    }
    prevSharp = false
    if (isLast) {
      const off = mul(per(vector), r)
      leftPts.push(sub(point, off))
      rightPts.push(add(point, off))
      continue
    }
    const off = mul(per(lrp(nextVector, vector, nextDpr)), r)
    tempLeft = sub(point, off)
    const nearEnd = i <= 3 || i >= points.length - 4
    if (nearEnd || dist2(prevLeft, tempLeft) > minDistance) { leftPts.push(tempLeft); prevLeft = tempLeft }
    tempRight = add(point, off)
    if (nearEnd || dist2(prevRight, tempRight) > minDistance) { rightPts.push(tempRight); prevRight = tempRight }
    prevVector = vector
  }

  const firstPoint = points[0].point as V
  const lastPoint: V = points.length > 1 ? (points[points.length - 1].point as V) : add(points[0].point as V, [1, 1])
  const startCap: V[] = [], endCap: V[] = []
  if (points.length === 1) {
    if (!(taperStart !== 0 || taperEnd !== 0) || o.last) return dot(firstPoint, firstRadius || r)
  } else {
    if (taperStart === 0 && rightPts.length) {
      const step = 1 / startCapSegments
      for (let t = step; t <= 1; t += step) startCap.push(rotAround(rightPts[0], firstPoint, fixedPI * t))
    }
    const direction = per(neg(points[points.length - 1].vector as V))
    if (taperEnd !== 0) endCap.push(lastPoint)
    else {
      const start = prj(lastPoint, direction, r)
      const step = 1 / endCapSegments
      for (let t = step; t < 1; t += step) endCap.push(rotAround(start, lastPoint, fixedPI * 3 * t))
    }
  }
  return [...leftPts, ...endCap, ...rightPts.reverse(), ...startCap]
}
