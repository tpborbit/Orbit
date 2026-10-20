/**
 * Generated ambience for café mode — no audio files, works offline, nothing to license.
 * One shared AudioContext; layers can be mixed (e.g. café + rain).
 * iPad Safari only allows audio to start from a tap, so `setLayer` must be called from a user gesture
 * the first time.
 */

export type AmbienceKind = 'cafe' | 'rain' | 'fire'

type Layer = { gain: GainNode; stop: () => void }

let ctx: AudioContext | null = null
let master: GainNode | null = null
const layers = new Map<AmbienceKind, Layer>()
const listeners = new Set<() => void>()

function audio(): AudioContext {
  if (!ctx) {
    const Ctx = window.AudioContext || (window as unknown as { webkitAudioContext: typeof AudioContext }).webkitAudioContext
    ctx = new Ctx()
    master = ctx.createGain()
    master.gain.value = 0.8
    master.connect(ctx.destination)
  }
  if (ctx.state === 'suspended') void ctx.resume()
  return ctx
}

/** A few seconds of noise, looped. colour: white | pink | brown */
function noiseBuffer(c: AudioContext, colour: 'white' | 'pink' | 'brown', seconds = 4) {
  const n = Math.floor(c.sampleRate * seconds)
  const buf = c.createBuffer(2, n, c.sampleRate)
  for (let ch = 0; ch < 2; ch++) {
    const d = buf.getChannelData(ch)
    let b0 = 0, b1 = 0, b2 = 0, b3 = 0, b4 = 0, b5 = 0, b6 = 0, last = 0
    for (let i = 0; i < n; i++) {
      const w = Math.random() * 2 - 1
      if (colour === 'white') d[i] = w * 0.5
      else if (colour === 'brown') {
        last = (last + 0.02 * w) / 1.02
        d[i] = last * 3.2
      } else {
        // Paul Kellet's pink noise filter
        b0 = 0.99886 * b0 + w * 0.0555179
        b1 = 0.99332 * b1 + w * 0.0750759
        b2 = 0.969 * b2 + w * 0.153852
        b3 = 0.8665 * b3 + w * 0.3104856
        b4 = 0.55 * b4 + w * 0.5329522
        b5 = -0.7616 * b5 - w * 0.016898
        d[i] = (b0 + b1 + b2 + b3 + b4 + b5 + b6 + w * 0.5362) * 0.11
        b6 = w * 0.115926
      }
    }
    // cross-fade the loop point so it doesn't click
    const f = Math.floor(c.sampleRate * 0.05)
    for (let i = 0; i < f; i++) {
      const k = i / f
      d[i] = d[i] * k + d[n - f + i] * (1 - k)
    }
  }
  return buf
}

function loop(c: AudioContext, buf: AudioBuffer) {
  const s = c.createBufferSource()
  s.buffer = buf
  s.loop = true
  s.start()
  return s
}

/** Slow random swell, so ambience breathes instead of hissing evenly. */
function lfo(c: AudioContext, target: AudioParam, rate: number, depth: number) {
  const o = c.createOscillator()
  const g = c.createGain()
  o.frequency.value = rate
  g.gain.value = depth
  o.connect(g).connect(target)
  o.start()
  return o
}

/** Random short events (cup clinks, droplets, crackles). */
function every(minMs: number, maxMs: number, fn: () => void) {
  let t: ReturnType<typeof setTimeout>
  let on = true
  const next = () => {
    t = setTimeout(() => {
      if (!on) return
      fn()
      next()
    }, minMs + Math.random() * (maxMs - minMs))
  }
  next()
  return () => {
    on = false
    clearTimeout(t)
  }
}

function clink(c: AudioContext, out: AudioNode) {
  // porcelain / spoon: a couple of inharmonic partials with a fast decay
  const t0 = c.currentTime
  const base = 1800 + Math.random() * 1600
  for (const [mul, amp] of [[1, 0.06], [2.76, 0.03], [5.4, 0.012]] as const) {
    const o = c.createOscillator()
    const g = c.createGain()
    o.type = 'sine'
    o.frequency.value = base * mul
    g.gain.setValueAtTime(0.0001, t0)
    g.gain.exponentialRampToValueAtTime(amp, t0 + 0.004)
    g.gain.exponentialRampToValueAtTime(0.0001, t0 + 0.35 + Math.random() * 0.3)
    o.connect(g).connect(out)
    o.start(t0)
    o.stop(t0 + 0.8)
  }
}

function burst(c: AudioContext, out: AudioNode, buf: AudioBuffer, freq: number, q: number, amp: number, len: number) {
  const s = c.createBufferSource()
  s.buffer = buf
  const f = c.createBiquadFilter()
  f.type = 'bandpass'
  f.frequency.value = freq
  f.Q.value = q
  const g = c.createGain()
  const t0 = c.currentTime
  g.gain.setValueAtTime(amp, t0)
  g.gain.exponentialRampToValueAtTime(0.0001, t0 + len)
  s.connect(f).connect(g).connect(out)
  s.start(t0, Math.random() * 2)
  s.stop(t0 + len + 0.05)
}

function build(kind: AmbienceKind): Layer {
  const c = audio()
  const gain = c.createGain()
  gain.gain.value = 0
  gain.connect(master!)
  const stops: Array<() => void> = []

  if (kind === 'cafe') {
    // murmur of voices: brown/pink noise shaped into the speech band, with slow swells
    const src = loop(c, noiseBuffer(c, 'pink', 6))
    const bp = c.createBiquadFilter()
    bp.type = 'bandpass'
    bp.frequency.value = 520
    bp.Q.value = 0.9
    const swell = c.createGain()
    swell.gain.value = 0.55
    const l1 = lfo(c, swell.gain, 0.13, 0.18)
    const l2 = lfo(c, bp.frequency, 0.07, 120)
    src.connect(bp).connect(swell).connect(gain)
    const room = loop(c, noiseBuffer(c, 'brown', 5))
    const lp = c.createBiquadFilter()
    lp.type = 'lowpass'
    lp.frequency.value = 260
    const rg = c.createGain()
    rg.gain.value = 0.25
    room.connect(lp).connect(rg).connect(gain)
    stops.push(() => [src, room, l1, l2].forEach((n) => n.stop()))
    stops.push(every(2500, 8000, () => clink(c, gain)))
  }

  if (kind === 'rain') {
    const src = loop(c, noiseBuffer(c, 'pink', 6))
    const hp = c.createBiquadFilter()
    hp.type = 'highpass'
    hp.frequency.value = 400
    const lp = c.createBiquadFilter()
    lp.type = 'lowpass'
    lp.frequency.value = 6500
    const sg = c.createGain()
    sg.gain.value = 0.7
    const l1 = lfo(c, sg.gain, 0.05, 0.12)
    src.connect(hp).connect(lp).connect(sg).connect(gain)
    const white = noiseBuffer(c, 'white', 3)
    stops.push(() => [src, l1].forEach((n) => n.stop()))
    stops.push(every(40, 220, () => burst(c, gain, white, 2500 + Math.random() * 3000, 6, 0.05 + Math.random() * 0.06, 0.03 + Math.random() * 0.04)))
  }

  if (kind === 'fire') {
    const src = loop(c, noiseBuffer(c, 'brown', 6))
    const lp = c.createBiquadFilter()
    lp.type = 'lowpass'
    lp.frequency.value = 500
    const fg = c.createGain()
    fg.gain.value = 0.8
    const l1 = lfo(c, fg.gain, 0.3, 0.2)
    src.connect(lp).connect(fg).connect(gain)
    const white = noiseBuffer(c, 'white', 3)
    stops.push(() => [src, l1].forEach((n) => n.stop()))
    stops.push(every(60, 900, () => burst(c, gain, white, 1200 + Math.random() * 2500, 2.5, 0.12 + Math.random() * 0.25, 0.02 + Math.random() * 0.05)))
  }

  return { gain, stop: () => stops.forEach((f) => f()) }
}

/** Turn a layer on (volume 0–1) or off (0). */
export function setLayer(kind: AmbienceKind, volume: number) {
  let l = layers.get(kind)
  if (volume <= 0) {
    if (l) {
      const c = audio()
      l.gain.gain.setTargetAtTime(0, c.currentTime, 0.25)
      const gone = l
      layers.delete(kind)
      setTimeout(() => {
        gone.stop()
        gone.gain.disconnect()
      }, 1500)
    }
    listeners.forEach((f) => f())
    return
  }
  if (!l) {
    l = build(kind)
    layers.set(kind, l)
  }
  const c = audio()
  l.gain.gain.setTargetAtTime(volume, c.currentTime, 0.4)
  listeners.forEach((f) => f())
}

export function stopAll() {
  for (const k of [...layers.keys()]) setLayer(k, 0)
}

export function activeLayers(): AmbienceKind[] {
  return [...layers.keys()]
}

export function onAmbienceChange(fn: () => void) {
  listeners.add(fn)
  return () => void listeners.delete(fn)
}
