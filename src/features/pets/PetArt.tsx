/* Original chibi-style desk pets drawn in SVG. All face right; the parent flips them.
 * Expressions: open (blinks), happy (^ ^), held (> < with blush), sleep (︶). */
export type PetKind = 'cat' | 'dog' | 'goose'
export type Face = 'open' | 'happy' | 'held' | 'sleep'

const INK = '#3b2a20'

function Eye({ x, y, face, side }: { x: number; y: number; face: Face; side: 'l' | 'r' }) {
  if (face === 'happy') return <path d={`M${x - 4} ${y + 2} Q${x} ${y - 4} ${x + 4} ${y + 2}`} stroke={INK} strokeWidth={2.6} fill="none" strokeLinecap="round" />
  if (face === 'sleep') return <path d={`M${x - 4} ${y} Q${x} ${y + 4} ${x + 4} ${y}`} stroke={INK} strokeWidth={2.4} fill="none" strokeLinecap="round" />
  if (face === 'held')
    return side === 'l' ? (
      <path d={`M${x - 3.5} ${y - 4} L${x + 2.5} ${y} L${x - 3.5} ${y + 4}`} stroke={INK} strokeWidth={2.6} fill="none" strokeLinecap="round" strokeLinejoin="round" />
    ) : (
      <path d={`M${x + 3.5} ${y - 4} L${x - 2.5} ${y} L${x + 3.5} ${y + 4}`} stroke={INK} strokeWidth={2.6} fill="none" strokeLinecap="round" strokeLinejoin="round" />
    )
  return (
    <g className="pet-eye">
      <ellipse cx={x} cy={y} rx={3.4} ry={4.2} fill={INK} />
      <circle cx={x + 1.2} cy={y - 1.6} r={1.2} fill="#fff" />
    </g>
  )
}

function Blush({ x, y, show }: { x: number; y: number; show: boolean }) {
  return <ellipse cx={x} cy={y} rx={4.5} ry={2.6} fill="#ff8fa8" opacity={show ? 0.75 : 0.32} />
}

function Cat({ face }: { face: Face }) {
  const flushed = face === 'held' || face === 'happy'
  return (
    <>
      <path className="pet-tail" d="M30 66 C12 62 8 42 20 32" stroke="#f3a85b" strokeWidth={9} fill="none" strokeLinecap="round" />
      <rect className="pet-leg-a" x={32} y={70} width={10} height={22} rx={5} fill="#f3a85b" />
      <rect className="pet-leg-b" x={46} y={70} width={10} height={22} rx={5} fill="#e59545" />
      <rect className="pet-leg-b" x={70} y={70} width={10} height={22} rx={5} fill="#e59545" />
      <rect className="pet-leg-a" x={84} y={70} width={10} height={22} rx={5} fill="#f3a85b" />
      <ellipse cx={60} cy={67} rx={36} ry={19} fill="#f6b26b" />
      <ellipse cx={66} cy={74} rx={22} ry={8} fill="#fde3c3" />
      <path d="M44 51 q2 7 0 12 M54 49 q2 7 0 13" stroke="#e08e3c" strokeWidth={3} fill="none" strokeLinecap="round" />
      <g className="pet-head">
        <path d="M68 33 L70 9 L86 24 Z" fill="#f6b26b" stroke="#f6b26b" strokeWidth={4} strokeLinejoin="round" />
        <path d="M94 23 L108 9 L108 34 Z" fill="#f6b26b" stroke="#f6b26b" strokeWidth={4} strokeLinejoin="round" />
        <path d="M72 28 L73 16 L81 24 Z" fill="#ffb4c2" />
        <path d="M98 24 L104 17 L104 29 Z" fill="#ffb4c2" />
        <circle cx={88} cy={44} r={24} fill="#f6b26b" />
        <path d="M80 23 q3 5 0 9 M88 21 q3 5 0 9" stroke="#e08e3c" strokeWidth={2.6} fill="none" strokeLinecap="round" />
        <Eye x={80} y={44} face={face} side="l" />
        <Eye x={97} y={44} face={face} side="r" />
        <Blush x={75} y={53} show={flushed} />
        <Blush x={103} y={53} show={flushed} />
        <path d="M86.5 50 L91.5 50 L89 53 Z" fill="#ff8fa8" />
        {face === 'held' ? (
          <ellipse cx={89} cy={58} rx={3.2} ry={3.6} fill="#c2416b" />
        ) : (
          <path d="M84 55 Q86.5 58.5 89 55 Q91.5 58.5 94 55" stroke={INK} strokeWidth={1.8} fill="none" strokeLinecap="round" />
        )}
        <path d="M68 50 L58 48 M68 54 L58 56 M110 50 L120 48 M110 54 L120 56" stroke="#c98a55" strokeWidth={1.4} strokeLinecap="round" />
      </g>
    </>
  )
}

function Dog({ face }: { face: Face }) {
  const flushed = face === 'held' || face === 'happy'
  return (
    <>
      <g className="pet-tail">
        <path d="M26 60 C14 56 12 46 20 40" stroke="#f2a65a" strokeWidth={11} fill="none" strokeLinecap="round" />
        <circle cx={20} cy={41} r={5} fill="#fff7ec" />
      </g>
      <g className="pet-leg-a">
        <rect x={32} y={72} width={11} height={20} rx={5.5} fill="#f2a65a" />
        <rect x={32} y={85} width={11} height={7} rx={3.5} fill="#fff7ec" />
      </g>
      <g className="pet-leg-b">
        <rect x={47} y={72} width={11} height={20} rx={5.5} fill="#e08d3f" />
        <rect x={47} y={85} width={11} height={7} rx={3.5} fill="#fff7ec" />
      </g>
      <g className="pet-leg-b">
        <rect x={70} y={72} width={11} height={20} rx={5.5} fill="#e08d3f" />
        <rect x={70} y={85} width={11} height={7} rx={3.5} fill="#fff7ec" />
      </g>
      <g className="pet-leg-a">
        <rect x={84} y={72} width={11} height={20} rx={5.5} fill="#f2a65a" />
        <rect x={84} y={85} width={11} height={7} rx={3.5} fill="#fff7ec" />
      </g>

      <ellipse cx={60} cy={68} rx={38} ry={19} fill="#f2a65a" />
      <ellipse cx={66} cy={76} rx={25} ry={8} fill="#fff7ec" />
      <g className="pet-head">
        <path d="M68 34 Q66 10 78 12 Q86 20 86 28 Z" fill="#e08d3f" />
        <path d="M96 26 Q100 8 110 14 Q112 26 108 36 Z" fill="#e08d3f" />
        <path d="M71 30 Q71 17 77 18 Q82 23 82 28 Z" fill="#ffd2a8" />
        <path d="M99 27 Q102 16 107 19 Q108 26 106 32 Z" fill="#ffd2a8" />
        <circle cx={88} cy={46} r={23} fill="#f2a65a" />
        <ellipse cx={95} cy={56} rx={14} ry={10} fill="#fff7ec" />
        <path d="M88 26 Q92 34 96 26" fill="#fff7ec" />
        <Eye x={81} y={44} face={face} side="l" />
        <Eye x={98} y={42} face={face} side="r" />
        <Blush x={76} y={53} show={flushed} />
        <Blush x={106} y={51} show={flushed} />
        <ellipse cx={103} cy={51} rx={4.2} ry={3.2} fill={INK} />
        <path d="M95 57 Q98 60 101 57" stroke={INK} strokeWidth={1.8} fill="none" strokeLinecap="round" />
        {(face === 'happy' || face === 'held') && <path d="M96 59 h6 v4 a3 3 0 0 1 -6 0 Z" fill="#ff7a93" />}
      </g>
    </>
  )
}

function Goose({ face }: { face: Face }) {
  const eye =
    face === 'happy' ? (
      <path d="M85 22 Q88 17 91 22" stroke={INK} strokeWidth={2.4} fill="none" strokeLinecap="round" />
    ) : face === 'sleep' ? (
      <path d="M85 20 Q88 23 91 20" stroke={INK} strokeWidth={2.2} fill="none" strokeLinecap="round" />
    ) : face === 'held' ? (
      <>
        <path d="M84 13 L92 16" stroke={INK} strokeWidth={2.4} strokeLinecap="round" />
        <path d="M91 17 L86 20 L91 23" stroke={INK} strokeWidth={2.4} fill="none" strokeLinecap="round" strokeLinejoin="round" />
      </>
    ) : (
      <g className="pet-eye">
        <circle cx={88} cy={20} r={3.2} fill={INK} />
        <circle cx={89} cy={18.8} r={1} fill="#fff" />
      </g>
    )
  return (
    <>
      <g className="pet-leg-a">
        <path d="M54 78 L52 93" stroke="#ff9f1c" strokeWidth={4} strokeLinecap="round" />
        <path d="M46 94 L58 94" stroke="#ff9f1c" strokeWidth={4.5} strokeLinecap="round" />
      </g>
      <g className="pet-leg-b">
        <path d="M64 78 L66 93" stroke="#f08a00" strokeWidth={4} strokeLinecap="round" />
        <path d="M60 94 L72 94" stroke="#f08a00" strokeWidth={4.5} strokeLinecap="round" />
      </g>
      <path d="M14 56 L30 52 L28 68 Z" fill="#f4f6fa" stroke="#dfe3ea" strokeWidth={2} strokeLinejoin="round" />
      <ellipse cx={56} cy={66} rx={34} ry={17} fill="#ffffff" stroke="#dfe3ea" strokeWidth={2} />
      <ellipse className="pet-wing" cx={50} cy={63} rx={20} ry={9.5} fill="#eef1f6" stroke="#dfe3ea" strokeWidth={1.5} />
      <g className="pet-head">
        <path d="M80 62 Q90 44 84 30" stroke="#dfe3ea" strokeWidth={16} fill="none" strokeLinecap="round" />
        <path d="M80 62 Q90 44 84 30" stroke="#ffffff" strokeWidth={13} fill="none" strokeLinecap="round" />
        <circle cx={86} cy={22} r={12.5} fill="#ffffff" stroke="#dfe3ea" strokeWidth={2} />
        <path d={face === 'held' ? 'M96 18 L112 15 L104 22 L112 29 L96 27 Z' : 'M96 18 L112 23 L96 28 Z'} fill="#ff9f1c" stroke="#ff9f1c" strokeWidth={2.5} strokeLinejoin="round" />
        {eye}
        <Blush x={84} y={28} show={face === 'held' || face === 'happy'} />
      </g>
    </>
  )
}

export function PetSprite({ kind, face }: { kind: PetKind; face: Face }) {
  return (
    <svg viewBox="0 0 122 100" width="100%" height="100%" aria-hidden overflow="visible">
      {kind === 'cat' ? <Cat face={face} /> : kind === 'dog' ? <Dog face={face} /> : <Goose face={face} />}
    </svg>
  )
}
