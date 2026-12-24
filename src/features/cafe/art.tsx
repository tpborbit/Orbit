import { useId } from 'react'
import type { DrinkId } from '../../stores/focus'

/* All café artwork is original and drawn in code (no image files). */

type Vessel = 'mug' | 'glass' | 'cup'
export interface DrinkInfo {
  label: string
  vessel: Vessel
  /** liquid layers bottom → top, as fractions of the full height */
  layers: Array<{ color: string; to: number }>
  /** foam / cream on top */
  top?: string
  /** mug / cup body colour */
  body?: string
  note: string
}

export const DRINKS: Record<DrinkId, DrinkInfo> = {
  americano: { label: 'Americano', vessel: 'mug', layers: [{ color: '#3b2416', to: 1 }], body: '#f4efe8', note: 'bold & simple' },
  matcha: { label: 'Matcha', vessel: 'glass', layers: [{ color: '#7fb069', to: 0.55 }, { color: '#cfe6b8', to: 1 }], note: 'calm & green' },
  cappuccino: { label: 'Cappuccino', vessel: 'cup', layers: [{ color: '#7a4a2b', to: 0.7 }, { color: '#e9d5bc', to: 1 }], top: '#f7ecdd', body: '#ffffff', note: 'foamy classic' },
  latte: { label: 'Latte', vessel: 'glass', layers: [{ color: '#5a3520', to: 0.3 }, { color: '#c89a6e', to: 0.55 }, { color: '#efdcc4', to: 1 }], note: 'smooth & milky' },
  mocha: { label: 'Mocha', vessel: 'mug', layers: [{ color: '#4a2a1d', to: 1 }], top: '#fff6ec', body: '#c9a27e', note: 'chocolatey' },
  blacktea: { label: 'Black Tea', vessel: 'cup', layers: [{ color: '#a5521b', to: 1 }], body: '#eaf2f6', note: 'warm & clear' },
  thaitea: { label: 'Thai tea', vessel: 'glass', layers: [{ color: '#c8581f', to: 0.7 }, { color: '#f2c79a', to: 1 }], note: 'sweet & orange' },
  cocoa: { label: 'Cocoa', vessel: 'mug', layers: [{ color: '#5a3322', to: 1 }], top: '#f7e6d4', body: '#c65b4e', note: 'a warm hug' },
  bluepea: { label: 'Blue pea lemonade', vessel: 'glass', layers: [{ color: '#3b4fb8', to: 0.45 }, { color: '#7a62c9', to: 0.72 }, { color: '#d9a6d8', to: 1 }], note: 'blue turns purple' },
  strawberry: { label: 'Strawberry milk', vessel: 'glass', layers: [{ color: '#e4586b', to: 0.35 }, { color: '#f6a9b6', to: 0.7 }, { color: '#fdebec', to: 1 }], note: 'pink & creamy' },
  lemontea: { label: 'Iced lemon tea', vessel: 'glass', layers: [{ color: '#b0561c', to: 0.6 }, { color: '#e39a3b', to: 1 }], note: 'bright & cool' },
}

export const SIZE_LABEL = { tall: 'Tall', grande: 'Grande', venti: 'Venti', unlimited: 'Unlimited' } as const

/** A drink in its vessel. `fill` 1 = full, 0 = empty. */
export function Cup({ drink, fill = 1, steam = false, name, size = 120, className }: { drink: DrinkId; fill?: number; steam?: boolean; name?: string; size?: number; className?: string }) {
  const d = DRINKS[drink]
  const id = useId().replace(/:/g, '')
  const f = Math.max(0, Math.min(1, fill))
  // interior box per vessel (in a 120×140 box)
  const box = d.vessel === 'glass' ? { x1: 30, x2: 90, top: 22, bot: 128 } : d.vessel === 'mug' ? { x1: 22, x2: 88, top: 40, bot: 124 } : { x1: 16, x2: 96, top: 58, bot: 112 }
  const h = box.bot - box.top
  const level = box.bot - h * 0.9 * f
  const body =
    d.vessel === 'glass'
      ? `M26 18 L94 18 L88 130 Q87 134 83 134 L37 134 Q33 134 32 130 Z`
      : d.vessel === 'mug'
        ? `M18 36 L92 36 L92 120 Q92 132 80 132 L30 132 Q18 132 18 120 Z`
        : `M10 54 L102 54 Q100 104 78 114 L34 114 Q12 104 10 54 Z`
  const inner =
    d.vessel === 'glass' ? `M30 20 L90 20 L85 128 L35 128 Z` : d.vessel === 'mug' ? `M22 38 L88 38 L88 120 Q88 128 80 128 L30 128 Q22 128 22 120 Z` : `M14 56 L98 56 Q96 102 76 110 L36 110 Q16 102 14 56 Z`
  return (
    <svg viewBox="0 0 120 150" width={size} height={(size * 150) / 120} className={className} role="img" aria-label={`${d.label}${f < 1 ? `, ${Math.round(f * 100)}% left` : ''}`}>
      <defs>
        <clipPath id={`in-${id}`}>
          <path d={inner} />
        </clipPath>
        <linearGradient id={`gl-${id}`} x1="0" x2="1">
          <stop offset="0" stopColor="#fff" stopOpacity="0.55" />
          <stop offset="0.25" stopColor="#fff" stopOpacity="0.08" />
          <stop offset="1" stopColor="#fff" stopOpacity="0.2" />
        </linearGradient>
      </defs>
      {/* saucer / shadow */}
      {d.vessel === 'cup' ? (
        <>
          <ellipse cx="56" cy="122" rx="52" ry="9" fill="#000" opacity="0.12" />
          <ellipse cx="56" cy="117" rx="50" ry="9" fill={d.body} stroke="#d9d2c8" strokeWidth="1.5" />
        </>
      ) : (
        <ellipse cx="58" cy="138" rx="40" ry="6" fill="#000" opacity="0.14" />
      )}
      {/* handle */}
      {d.vessel === 'mug' && <path d="M92 52 Q114 52 114 76 Q114 100 92 100" fill="none" stroke={d.body} strokeWidth="9" strokeLinecap="round" />}
      {d.vessel === 'cup' && <path d="M100 62 Q118 64 112 82 Q106 96 90 98" fill="none" stroke={d.body} strokeWidth="6" strokeLinecap="round" />}
      {/* vessel body */}
      <path d={body} fill={d.vessel === 'glass' ? 'rgba(255,255,255,0.35)' : d.body} stroke={d.vessel === 'glass' ? 'rgba(80,80,90,0.35)' : 'rgba(0,0,0,0.12)'} strokeWidth="2" />
      {/* liquid */}
      <g clipPath={`url(#in-${id})`} style={{ transition: 'all 1s linear' }}>
        {d.vessel !== 'glass' && <rect x="0" y="0" width="120" height="150" fill={d.vessel === 'mug' ? '#2a1a10' : '#f3ece3'} opacity={d.vessel === 'mug' ? 0.12 : 0.6} />}
        {d.layers.map((l, i) => {
          const from = i === 0 ? 0 : d.layers[i - 1].to
          // layer boundaries in the full drink; clip each to the current level
          const y1 = box.bot - h * 0.9 * l.to
          const y2 = box.bot - h * 0.9 * from
          const top = Math.max(y1, level)
          if (top >= y2) return null
          return <rect key={i} x="0" y={top} width="120" height={y2 - top} fill={l.color} style={{ transition: 'y 1s linear, height 1s linear' }} />
        })}
        {d.top && f > 0.04 && <ellipse cx="58" cy={level + 1} rx="44" ry={d.vessel === 'cup' ? 7 : 5} fill={d.top} />}
        {drink === 'cappuccino' && f > 0.85 && <path d={`M58 ${level + 5} c-6 -7 -15 -1 -8 5 l8 6 l8 -6 c7 -6 -2 -12 -8 -5 z`} fill="#c9a27e" opacity="0.9" />}
        {d.vessel === 'glass' && f > 0.05 && Array.from({ length: 4 }, (_, i) => <rect key={i} x={38 + i * 12} y={level + 6 + (i % 2) * 14} width="9" height="9" rx="2" fill="#fff" opacity="0.45" transform={`rotate(${i * 17} ${42 + i * 12} ${level + 10})`} />)}
      </g>
      {/* glass shine */}
      {d.vessel === 'glass' && <path d={body} fill={`url(#gl-${id})`} />}
      {d.vessel === 'glass' && f > 0.05 && <rect x="64" y="0" width="5" height={Math.max(30, level)} rx="2.5" fill="#f25f5c" transform="rotate(14 66 20)" />}
      {/* sleeve with the name */}
      {name && d.vessel !== 'cup' && (
        <g>
          <path d={d.vessel === 'glass' ? 'M29 70 L91 70 L89 96 L31 96 Z' : 'M18 68 L92 68 L92 94 L18 94 Z'} fill="#b48a5f" />
          <text x="58" y="86" textAnchor="middle" fontSize="11" fontFamily="'Marker Felt','Noteworthy','Comic Sans MS',cursive" fill="#fff8ee">
            {name.length > 11 ? name.slice(0, 10) + '…' : name}
          </text>
        </g>
      )}
      {/* steam */}
      {steam && f > 0.05 && d.vessel !== 'glass' && (
        <g fill="none" stroke="#fff" strokeOpacity="0.8" strokeWidth="3" strokeLinecap="round" className="cafe-steam">
          <path d="M44 12 q-6 -8 0 -16 q6 -8 0 -16" />
          <path d="M58 8 q-6 -8 0 -16 q6 -8 0 -16" />
          <path d="M72 12 q-6 -8 0 -16 q6 -8 0 -16" />
        </g>
      )}
    </svg>
  )
}

/* ------------------------------- The room ------------------------------- */

export type DayPart = 'morning' | 'day' | 'sunset' | 'night'
export const dayPart = (h: number): DayPart => (h >= 5 && h < 10 ? 'morning' : h >= 10 && h < 17 ? 'day' : h >= 17 && h < 19 ? 'sunset' : 'night')

const SKY: Record<DayPart, [string, string]> = {
  morning: ['#ffd9b0', '#bfe2ff'],
  day: ['#8fc9ff', '#e4f3ff'],
  sunset: ['#ff8f6b', '#ffd37a'],
  night: ['#0d1836', '#2b3b6e'],
}

/** Café interior with a big window; the view follows the real time of day. */
export function CafeRoom({ part, rain }: { part: DayPart; rain: boolean }) {
  const id = useId().replace(/:/g, '')
  const [s1, s2] = SKY[part]
  const night = part === 'night'
  const building = night ? '#1b2547' : part === 'sunset' ? '#9b5a63' : '#9fb3c8'
  return (
    <svg viewBox="0 0 1000 620" preserveAspectRatio="xMidYMid slice" className="absolute inset-0 h-full w-full" aria-hidden>
      <defs>
        <linearGradient id={`sky-${id}`} x1="0" y1="0" x2="0" y2="1">
          <stop offset="0" stopColor={s1} />
          <stop offset="1" stopColor={s2} />
        </linearGradient>
        <linearGradient id={`wood-${id}`} x1="0" y1="0" x2="0" y2="1">
          <stop offset="0" stopColor="#b07a4f" />
          <stop offset="1" stopColor="#7d5133" />
        </linearGradient>
        <radialGradient id={`glow-${id}`}>
          <stop offset="0" stopColor="#ffd98a" stopOpacity="0.55" />
          <stop offset="1" stopColor="#ffd98a" stopOpacity="0" />
        </radialGradient>
        <clipPath id={`win-${id}`}>
          <rect x="130" y="70" width="740" height="300" rx="10" />
        </clipPath>
      </defs>
      {/* wall + wainscot */}
      <rect width="1000" height="620" fill={night ? '#3a2c25' : '#ead9c4'} />
      <rect y="400" width="1000" height="220" fill={night ? '#2a1d17' : '#c29a74'} />
      <rect y="396" width="1000" height="8" fill={night ? '#1e140f' : '#a67b55'} />
      {/* window view */}
      <g clipPath={`url(#win-${id})`}>
        <rect x="130" y="70" width="740" height="300" fill={`url(#sky-${id})`} />
        {night ? (
          <>
            <circle cx="760" cy="125" r="22" fill="#f4f1d0" />
            <circle cx="770" cy="118" r="20" fill={s1} />
            {Array.from({ length: 22 }, (_, i) => (
              <circle key={i} cx={150 + ((i * 137) % 700)} cy={85 + ((i * 53) % 120)} r={i % 3 ? 1.2 : 2} fill="#fff" opacity="0.8" />
            ))}
          </>
        ) : (
          <circle cx={part === 'sunset' ? 300 : 720} cy={part === 'sunset' ? 300 : 130} r="34" fill="#fff6c9" opacity="0.9" />
        )}
        {/* skyline */}
        {[
          [130, 250, 90], [215, 210, 70], [280, 265, 110], [385, 200, 80], [460, 240, 120], [575, 190, 70], [640, 230, 100], [735, 205, 85], [815, 255, 70],
        ].map(([x, y, w], i) => (
          <g key={i}>
            <rect x={x} y={y} width={w} height={370 - y} fill={building} opacity={0.75 + (i % 3) * 0.08} />
            {Array.from({ length: Math.floor((370 - y) / 26) }, (_, r) =>
              Array.from({ length: Math.floor(w / 22) }, (_, c) => (
                <rect key={`${r}-${c}`} x={x + 7 + c * 22} y={y + 10 + r * 26} width="9" height="12" fill={night ? ((r + c + i) % 3 ? '#ffd76a' : '#2c3760') : '#ffffff'} opacity={night ? 0.85 : 0.35} />
              )),
            )}
          </g>
        ))}
        {/* street trees */}
        {[190, 430, 690].map((x) => (
          <g key={x}>
            <rect x={x - 4} y="320" width="8" height="50" fill={night ? '#20160f' : '#6b4a33'} />
            <circle cx={x} cy="312" r="34" fill={night ? '#1d3a2c' : '#5f9e6e'} />
            <circle cx={x + 22} cy="326" r="24" fill={night ? '#1a3327' : '#6fb17d'} />
          </g>
        ))}
        {rain &&
          Array.from({ length: 70 }, (_, i) => (
            <line key={i} x1={130 + ((i * 97) % 740)} y1={70 + ((i * 41) % 300)} x2={124 + ((i * 97) % 740)} y2={88 + ((i * 41) % 300)} stroke="#dfe9f5" strokeOpacity="0.55" strokeWidth="1.6" className="cafe-rain" style={{ animationDelay: `${-(i % 10) * 0.08}s` }} />
          ))}
      </g>
      {/* window frame */}
      <rect x="130" y="70" width="740" height="300" rx="10" fill="none" stroke={night ? '#24170f' : '#fbf6ee'} strokeWidth="14" />
      <line x1="500" y1="70" x2="500" y2="370" stroke={night ? '#24170f' : '#fbf6ee'} strokeWidth="10" />
      <rect x="116" y="368" width="768" height="16" rx="4" fill={night ? '#24170f' : '#f4ebdd'} />
      {/* plants on the sill */}
      {[170, 820].map((x) => (
        <g key={x}>
          <path d={`M${x - 16} 368 L${x + 16} 368 L${x + 12} 340 L${x - 12} 340 Z`} fill="#c8694f" />
          <path d={`M${x} 340 C${x - 30} 320 ${x - 20} 300 ${x - 6} 296 M${x} 340 C${x + 26} 318 ${x + 20} 300 ${x + 8} 292 M${x} 340 C${x} 310 ${x + 2} 300 ${x} 286`} stroke="#3f8f5a" strokeWidth="6" strokeLinecap="round" fill="none" />
        </g>
      ))}
      {/* pendant lamps */}
      {[300, 700].map((x) => (
        <g key={x}>
          <line x1={x} y1="0" x2={x} y2="40" stroke="#2b2b2b" strokeWidth="2" />
          {night && <circle cx={x} cy="70" r="150" fill={`url(#glow-${id})`} />}
          <path d={`M${x - 26} 64 Q${x} 26 ${x + 26} 64 Z`} fill="#2f3a35" />
          <ellipse cx={x} cy="64" rx="26" ry="5" fill={night ? '#ffe7a6' : '#3c4943'} />
        </g>
      ))}
      {/* menu board */}
      <g transform="translate(905 120)">
        <rect x="-18" y="0" width="80" height="120" rx="6" fill="#2d332f" stroke="#8b6a4b" strokeWidth="5" />
        {[22, 42, 62, 82].map((y, i) => (
          <rect key={y} x="-6" y={y} width={[48, 38, 44, 30][i]} height="4" rx="2" fill="#e9e4d8" opacity="0.7" />
        ))}
      </g>
      {/* night dimming */}
      {night && <rect width="1000" height="620" fill="#0b0716" opacity="0.18" />}
      {/* front table */}
      <path d="M-20 520 Q500 470 1020 520 L1020 620 L-20 620 Z" fill={`url(#wood-${id})`} />
      <path d="M-20 520 Q500 470 1020 520" fill="none" stroke="#d3a57a" strokeWidth="4" opacity="0.6" />
    </svg>
  )
}

/* ------------------------------- People ------------------------------- */

export interface Patron {
  name: string
  activity: string
  shirt: string
  hair: string
  skin: string
  prop: 'laptop' | 'book' | 'notebook' | 'headphones'
}

export const PATRONS: Patron[] = [
  { name: 'Mina', activity: 'reading a book', shirt: '#e98a6b', hair: '#2b1d16', skin: '#f2c9a5', prop: 'book' },
  { name: 'Theo', activity: 'coding an app', shirt: '#6b8fe9', hair: '#6b4426', skin: '#d9a47c', prop: 'laptop' },
  { name: 'Ana', activity: 'writing in her journal', shirt: '#7fbf8e', hair: '#a4572f', skin: '#f6d6bd', prop: 'notebook' },
  { name: 'Kai', activity: 'studying with music', shirt: '#b88be0', hair: '#141414', skin: '#b57c55', prop: 'headphones' },
]

/** A person at a small table, drawn at the origin (about 160×190). */
export function PatronFigure({ p, flip }: { p: Patron; flip?: boolean }) {
  return (
    <g transform={flip ? 'scale(-1 1) translate(-160 0)' : undefined}>
      {/* chair back */}
      <rect x="28" y="70" width="70" height="90" rx="14" fill="#5b3f2c" opacity="0.9" />
      <g className="cafe-bob">
        {/* body */}
        <path d="M38 170 Q36 110 70 104 Q104 110 102 170 Z" fill={p.shirt} />
        {/* head */}
        <circle cx="70" cy="80" r="24" fill={p.skin} />
        {/* calm, focused face: eyes looking down at their work */}
        <path d="M60 84 q4 3 8 0 M76 84 q4 3 8 0" stroke="#3a2a22" strokeWidth="2" strokeLinecap="round" fill="none" />
        <path d="M66 94 q4 2.5 8 0" stroke="#a0524a" strokeWidth="2" strokeLinecap="round" fill="none" />
        <circle cx="58" cy="90" r="3" fill="#ff8a7a" opacity="0.35" />
        <circle cx="86" cy="90" r="3" fill="#ff8a7a" opacity="0.35" />
        <path d="M46 80 Q46 52 70 52 Q96 52 94 82 Q90 66 70 64 Q52 64 46 80 Z" fill={p.hair} />
        {p.prop === 'headphones' && (
          <>
            <path d="M44 80 Q44 46 70 46 Q96 46 96 80" fill="none" stroke="#2e2e38" strokeWidth="5" />
            <rect x="38" y="74" width="12" height="18" rx="5" fill="#2e2e38" />
            <rect x="90" y="74" width="12" height="18" rx="5" fill="#2e2e38" />
          </>
        )}
        {/* arm towards the table */}
        <path d="M92 130 Q118 140 128 150" stroke={p.shirt} strokeWidth="14" strokeLinecap="round" fill="none" />
      </g>
      {/* table */}
      <rect x="84" y="148" width="76" height="8" rx="3" fill="#8a5d3b" />
      <rect x="118" y="156" width="6" height="34" fill="#6d4a30" />
      {p.prop === 'laptop' && (
        <g className="cafe-type">
          <path d="M104 148 L150 148 L156 118 L114 118 Z" fill="#c7ccd6" />
          <rect x="100" y="146" width="58" height="4" rx="2" fill="#9aa1ad" />
        </g>
      )}
      {(p.prop === 'book' || p.prop === 'headphones') && (
        <g>
          <path d="M104 146 L126 140 L148 146 L148 150 L126 145 L104 150 Z" fill="#fefaf1" />
          <path d="M126 140 L126 145" stroke="#c9bfae" />
          <rect x="102" y="148" width="48" height="3" fill={p.prop === 'book' ? '#c24b4b' : '#4b6dc2'} />
        </g>
      )}
      {p.prop === 'notebook' && (
        <g>
          <rect x="104" y="141" width="40" height="8" rx="1.5" fill="#fff" transform="rotate(-4 124 145)" />
          <line x1="140" y1="132" x2="128" y2="146" stroke="#333" strokeWidth="3" strokeLinecap="round" className="cafe-write" />
        </g>
      )}
      {/* small cup */}
      <rect x="146" y="136" width="10" height="12" rx="2" fill="#fff" />
    </g>
  )
}
