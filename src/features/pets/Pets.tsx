/* Desk pets (Cute mode): a cat, a dog and a goose that wander around the screen.
 * - walk along the height they were last dropped at (bottom of the screen by default)
 * - finger/mouse: tap for a reaction, hold-and-drag to carry them anywhere (they get flustered)
 * - Apple Pencil goes straight through them to whatever is underneath, so they never block writing */
import { useEffect, useRef, useState } from 'react'
import { useSettings } from '../../stores/settings'
import { BREEDS, PetSprite, breedOf, type Face, type PetKind, type Species } from './PetArt'

type Mode = 'walk' | 'idle' | 'sleep' | 'held' | 'happy'

const BASE_W = 76
const BASE_H = 62
const LINES: Record<Species, { held: string[]; drop: string[]; tap: string[] }> = {
  cat: { held: ['nya?!', 'mrrp~ ♥', '(=^･ω･^=)'], drop: ['purr~ ♥', 'mew ♥'], tap: ['meow!', 'mrrrow ♥'] },
  dog: { held: ['wheee! ♥', 'up up!', 'woof?!'], drop: ['again! again!', 'wag wag ♥'], tap: ['woof!', 'bork ♥'] },
  goose: { held: ['HONK?!', 'put me down!!', 'hjonk >:('], drop: ['…fine. ♥', 'honk.'], tap: ['HONK!', 'honk honk'] },
  penguin: { held: ['flap flap!', 'wheee~ ♥', 'brrr?!'], drop: ['waddle waddle ♥', 'squawk ♥'], tap: ['squawk!', 'pip pip ♥'] },
}
const pick = <T,>(a: T[]) => a[Math.floor(Math.random() * a.length)]
const STORE = 'orbit-pets'

type Saved = Partial<Record<PetKind, { x: number; bottom: number }>>
function loadSaved(): Saved {
  try {
    return JSON.parse(localStorage.getItem(STORE) ?? '{}') as Saved
  } catch {
    return {}
  }
}
function savePos(kind: PetKind, x: number, bottom: number) {
  try {
    const s = loadSaved()
    s[kind] = { x: Math.round(x), bottom: Math.round(bottom) }
    localStorage.setItem(STORE, JSON.stringify(s))
  } catch {
    /* ignore */
  }
}
const reducedMotion = () => document.documentElement.classList.contains('reduce-motion') || window.matchMedia('(prefers-reduced-motion: reduce)').matches

export function Pets() {
  const s = useSettings()
  const pets = (s.pets ?? []).filter((k): k is PetKind => BREEDS.some((b) => b.id === k))
  if (!s.cute || !pets.length) return null
  return (
    <>
      {pets.map((k, i) => (
        <Pet key={k} kind={k} index={i} />
      ))}
    </>
  )
}

function Pet({ kind, index }: { kind: PetKind; index: number }) {
  const breed = breedOf(kind)
  const W = Math.round(BASE_W * breed.scale)
  const H = Math.round(BASE_H * breed.scale)
  const el = useRef<HTMLDivElement>(null)
  const body = useRef<HTMLDivElement>(null)
  const [mode, setMode] = useState<Mode>('walk')
  const [bubble, setBubble] = useState<string | null>(null)
  const [hearts, setHearts] = useState(0)
  const st = useRef(
    (() => {
      const saved = loadSaved()[kind]
      return {
        x: saved?.x ?? window.innerWidth * (0.12 + ((0.19 * index) % 0.78)),
        bottom: saved?.bottom ?? 8,
        dir: index % 2 ? -1 : 1,
        mode: 'walk' as Mode,
        until: performance.now() + 3000 + Math.random() * 4000,
        swing: 0,
      }
    })(),
  )
  const setM = (m: Mode, ms: number) => {
    st.current.mode = m
    st.current.until = performance.now() + ms
    setMode(m)
  }
  const say = (text: string, ms = 1800) => {
    setBubble(text)
    window.clearTimeout(bubbleTimer.current)
    bubbleTimer.current = window.setTimeout(() => setBubble(null), ms)
  }
  const bubbleTimer = useRef(0)

  // movement loop
  useEffect(() => {
    let raf = 0
    let last = performance.now()
    const tick = (now: number) => {
      const dt = Math.min(0.05, (now - last) / 1000)
      last = now
      const p = st.current
      const maxX = Math.max(0, window.innerWidth - W)
      const maxB = Math.max(0, window.innerHeight - H - 4)
      if (p.mode !== 'held') {
        if (p.mode === 'walk' && !reducedMotion()) {
          p.x += p.dir * breed.speed * dt
          if (p.x <= 0 || p.x >= maxX) p.dir = p.x <= 0 ? 1 : -1
        }
        if (now > p.until) {
          // next mood: mostly wander, sometimes pause, the cat naps the most
          const r = Math.random()
          const nap = breed.species === 'cat' ? 0.25 : breed.species === 'dog' ? 0.12 : 0.06
          if (reducedMotion()) setM(r < 0.5 ? 'idle' : 'sleep', 8000)
          else if (r < nap) setM('sleep', 6000 + Math.random() * 6000)
          else if (r < nap + 0.25) setM('idle', 1500 + Math.random() * 2500)
          else {
            if (Math.random() < 0.35) p.dir = -p.dir as 1 | -1
            setM('walk', 4000 + Math.random() * 6000)
          }
        }
        p.swing *= 0.85
      }
      p.x = Math.min(Math.max(0, p.x), maxX)
      p.bottom = Math.min(Math.max(0, p.bottom), maxB)
      if (el.current) el.current.style.transform = `translate3d(${p.x}px, ${-p.bottom}px, 0)`
      if (body.current) body.current.style.transform = `scaleX(${p.dir}) rotate(${p.swing * p.dir}deg)`
      raf = requestAnimationFrame(tick)
    }
    raf = requestAnimationFrame(tick)
    return () => cancelAnimationFrame(raf)
  }, [kind])

  useEffect(() => () => window.clearTimeout(bubbleTimer.current), [])

  const onPointerDown = (e: React.PointerEvent<HTMLDivElement>) => {
    const node = el.current!
    if (e.pointerType === 'pen') {
      // Pencil: hand the stroke to whatever is under the pet (the page, a button…)
      node.style.pointerEvents = 'none'
      try {
        node.releasePointerCapture(e.pointerId)
      } catch {
        /* ignore */
      }
      const under = document.elementFromPoint(e.clientX, e.clientY)
      const n = e.nativeEvent
      under?.dispatchEvent(
        new PointerEvent('pointerdown', {
          bubbles: true,
          cancelable: true,
          composed: true,
          pointerId: n.pointerId,
          pointerType: n.pointerType,
          isPrimary: n.isPrimary,
          clientX: n.clientX,
          clientY: n.clientY,
          screenX: n.screenX,
          screenY: n.screenY,
          pressure: n.pressure,
          tiltX: n.tiltX,
          tiltY: n.tiltY,
          width: n.width,
          height: n.height,
          button: n.button,
          buttons: n.buttons,
        }),
      )
      const restore = (ev: PointerEvent) => {
        if (ev.pointerId !== e.pointerId) return
        node.style.pointerEvents = ''
        window.removeEventListener('pointerup', restore, true)
        window.removeEventListener('pointercancel', restore, true)
      }
      window.addEventListener('pointerup', restore, true)
      window.addEventListener('pointercancel', restore, true)
      e.stopPropagation()
      return
    }
    if (e.button !== 0) return
    e.preventDefault()
    e.stopPropagation()
    try {
      node.setPointerCapture(e.pointerId)
    } catch {
      /* not capturable (e.g. synthetic event) — window listeners still track it */
    }
    const p = st.current
    const r = node.getBoundingClientRect()
    const off = { x: e.clientX - r.left, y: e.clientY - r.top }
    const start = { x: e.clientX, y: e.clientY, t: performance.now() }
    let lastX = e.clientX
    let held = false
    const move = (ev: PointerEvent) => {
      if (ev.pointerId !== e.pointerId) return
      if (!held && Math.hypot(ev.clientX - start.x, ev.clientY - start.y) > 6) {
        held = true
        setM('held', 1e9)
        say(pick(LINES[breed.species].held), 1e9)
      }
      if (!held) return
      p.x = ev.clientX - off.x
      p.bottom = window.innerHeight - (ev.clientY - off.y + H)
      // swing with the drag direction
      p.swing = Math.max(-28, Math.min(28, p.swing * 0.6 + (ev.clientX - lastX) * 1.6))
      if (Math.abs(ev.clientX - lastX) > 1) p.dir = ev.clientX > lastX ? 1 : -1
      lastX = ev.clientX
      // follow the finger right away (don't wait for the next animation frame)
      if (el.current) el.current.style.transform = `translate3d(${p.x}px, ${-p.bottom}px, 0)`
    }
    const up = (ev: PointerEvent) => {
      if (ev.pointerId !== e.pointerId) return
      window.removeEventListener('pointermove', move)
      window.removeEventListener('pointerup', up)
      window.removeEventListener('pointercancel', up)
      setM('happy', 1800)
      setHearts((h) => h + 1)
      if (held) {
        say(pick(LINES[breed.species].drop))
        savePos(kind, p.x, p.bottom)
      } else say(pick(LINES[breed.species].tap))
    }
    window.addEventListener('pointermove', move)
    window.addEventListener('pointerup', up)
    window.addEventListener('pointercancel', up)
  }

  const face: Face = mode === 'held' ? 'held' : mode === 'happy' ? 'happy' : mode === 'sleep' ? 'sleep' : 'open'
  return (
    <div
      ref={el}
      className={`pet pet-${breed.species} pet-${mode} fixed bottom-0 left-0 z-[58] touch-none select-none`}
      style={{ width: W, height: H, cursor: mode === 'held' ? 'grabbing' : 'grab' }}
      onPointerDown={onPointerDown}
      onContextMenu={(e) => e.preventDefault()}
      role="img"
      aria-label={`${breed.label} pet — drag to move`}
      data-testid={`pet-${kind}`}
      data-mode={mode}
    >
      {bubble && (
        <div className="pet-bubble pointer-events-none absolute bottom-[calc(100%+4px)] left-1/2 -translate-x-1/2 rounded-full bg-white px-2.5 py-1 text-[12px] font-bold whitespace-nowrap text-[#3b2a20] shadow-[0_3px_10px_rgba(0,0,0,0.15)]" data-testid="pet-bubble">
          {bubble}
        </div>
      )}
      {mode === 'sleep' && <div className="pet-zzz pointer-events-none absolute -top-2 right-1 text-[13px] font-bold text-[var(--accent-text)]">z z</div>}
      {hearts > 0 && mode === 'happy' && (
        <div key={hearts} className="pointer-events-none absolute inset-x-0 -top-1 flex justify-center gap-1">
          {[0, 1, 2].map((i) => (
            <span key={i} className="pet-heart text-[14px] text-[#ff6b93]" style={{ animationDelay: `${i * 0.12}s` }}>
              ♥
            </span>
          ))}
        </div>
      )}
      <div ref={body} className="pet-body h-full w-full">
        <div className="pet-bob h-full w-full">
          <PetSprite kind={kind} face={face} />
        </div>
      </div>
    </div>
  )
}
