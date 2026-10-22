/* Original chibi-style desk pets drawn in SVG (viewBox 122×100, ground ≈ y 94). All face right;
 * the parent flips them. Expressions: open (blinks), happy (^ ^), held (> < with blush), sleep (︶). */
export type Face = 'open' | 'happy' | 'held' | 'sleep' | 'determined'
export type Species = 'cat' | 'dog' | 'goose' | 'penguin'
/** 'cat', 'dog' and 'goose' are the original ginger cat, shiba and goose (kept for saved settings) */
export type PetKind =
  | 'cat'
  | 'cat-siamese'
  | 'cat-oreo'
  | 'cat-persian'
  | 'dog'
  | 'dog-husky'
  | 'dog-pom'
  | 'dog-golden'
  | 'dog-pug'
  | 'dog-chihuahua'
  | 'dog-maltese'
  | 'dog-poodle'
  | 'goose'
  | 'penguin'

export interface Breed {
  id: PetKind
  label: string
  species: Species
  /** drawn size relative to the standard pet */
  scale: number
  /** walking speed, px/s */
  speed: number
}
export const BREEDS: Breed[] = [
  { id: 'cat', label: 'Ginger', species: 'cat', scale: 1, speed: 26 },
  { id: 'cat-siamese', label: 'Siamese', species: 'cat', scale: 1, speed: 28 },
  { id: 'cat-oreo', label: 'Oreo', species: 'cat', scale: 1, speed: 27 },
  { id: 'cat-persian', label: 'Persian', species: 'cat', scale: 1.05, speed: 18 },
  { id: 'dog', label: 'Shiba', species: 'dog', scale: 1, speed: 38 },
  { id: 'dog-husky', label: 'Husky', species: 'dog', scale: 1.1, speed: 44 },
  { id: 'dog-pom', label: 'Pomeranian', species: 'dog', scale: 0.82, speed: 34 },
  { id: 'dog-golden', label: 'Golden', species: 'dog', scale: 1.15, speed: 40 },
  { id: 'dog-pug', label: 'Pug', species: 'dog', scale: 0.92, speed: 26 },
  { id: 'dog-chihuahua', label: 'Chihuahua', species: 'dog', scale: 0.78, speed: 40 },
  { id: 'dog-maltese', label: 'Maltese', species: 'dog', scale: 0.88, speed: 30 },
  { id: 'dog-poodle', label: 'Poodle', species: 'dog', scale: 1, speed: 34 },
  { id: 'goose', label: 'Goose', species: 'goose', scale: 1, speed: 32 },
  { id: 'penguin', label: 'Penguin', species: 'penguin', scale: 0.95, speed: 16 },
]
export const breedOf = (k: string): Breed => BREEDS.find((b) => b.id === k) ?? BREEDS[0]

const INK = '#3b2a20'
const PINK = '#ff8fa8'

/* ------------------------------- shared face bits ------------------------------- */

function Eye({ x, y, face, side, iris, line = INK, big = 1 }: { x: number; y: number; face: Face; side: 'l' | 'r'; iris?: string; line?: string; big?: number }) {
  if (face === 'happy') return <path d={`M${x - 4} ${y + 2} Q${x} ${y - 4} ${x + 4} ${y + 2}`} stroke={line} strokeWidth={2.6} fill="none" strokeLinecap="round" />
  if (face === 'sleep') return <path d={`M${x - 4} ${y} Q${x} ${y + 4} ${x + 4} ${y}`} stroke={line} strokeWidth={2.4} fill="none" strokeLinecap="round" />
  if (face === 'held')
    return side === 'l' ? (
      <path d={`M${x - 3.5} ${y - 4} L${x + 2.5} ${y} L${x - 3.5} ${y + 4}`} stroke={line} strokeWidth={2.6} fill="none" strokeLinecap="round" strokeLinejoin="round" />
    ) : (
      <path d={`M${x + 3.5} ${y - 4} L${x - 2.5} ${y} L${x + 3.5} ${y + 4}`} stroke={line} strokeWidth={2.6} fill="none" strokeLinecap="round" strokeLinejoin="round" />
    )
  return (
    <g className="pet-eye">
      {/* determined: little slanted brows (break's over — let's go!) */}
      {face === 'determined' && (
        <path d={side === 'l' ? `M${x - 5} ${y - 9} L${x + 3} ${y - 6}` : `M${x + 5} ${y - 9} L${x - 3} ${y - 6}`} stroke={line} strokeWidth={2.4} strokeLinecap="round" />
      )}
      {iris && <ellipse cx={x} cy={y} rx={4.2 * big} ry={5 * big} fill={iris} />}
      <ellipse cx={x} cy={y} rx={(iris ? 2.3 : 3.4) * big} ry={(iris ? 3.4 : 4.2) * big} fill={INK} />
      <circle cx={x + 1.2 * big} cy={y - 1.6 * big} r={1.2 * big} fill="#fff" />
    </g>
  )
}
const Blush = ({ x, y, show }: { x: number; y: number; show: boolean }) => <ellipse cx={x} cy={y} rx={4.5} ry={2.6} fill={PINK} opacity={show ? 0.75 : 0.32} />
const Fluff = ({ pts, r, fill }: { pts: Array<[number, number]>; r: number; fill: string }) => (
  <>
    {pts.map(([x, y], i) => (
      <circle key={i} cx={x} cy={y} r={r} fill={fill} />
    ))}
  </>
)

/* ------------------------------------- cats ------------------------------------- */

interface CatLook {
  body: string
  shade: string
  belly: string
  /** siamese colour points (ears, face mask, legs, tail) */
  points?: string
  tux?: boolean
  fluffy?: boolean
  stripes?: string
  iris?: string
  eyeLine?: string
  mouthLine?: string
  whisker: string
  /** soft outline for pale coats so they show on white pages */
  outline?: string
}
const CAT_LOOKS: Record<string, CatLook> = {
  cat: { body: '#f6b26b', shade: '#e59545', belly: '#fde3c3', stripes: '#e08e3c', whisker: '#c98a55' },
  'cat-siamese': { body: '#f4e8d6', shade: '#e8d8c0', belly: '#fbf4ea', points: '#6b4a3a', iris: '#59b4ff', eyeLine: '#f7efe6', mouthLine: '#f7efe6', whisker: '#d9c8b0' },
  'cat-oreo': { body: '#2e2d33', shade: '#232228', belly: '#ffffff', tux: true, iris: '#c8e05a', eyeLine: '#f2f2f2', whisker: '#ffffff' },
  'cat-persian': { body: '#f7ead9', shade: '#ead6bd', belly: '#fffaf3', fluffy: true, iris: '#f0a24a', whisker: '#d8c2a6', outline: '#d6bf9f' },
}

const CAT_FLUFF: Array<[number, number]> = [[28, 62], [32, 76], [46, 82], [62, 84], [78, 82], [90, 74], [36, 52], [52, 49], [68, 50]]
const CAT_CHEEKS: Array<[number, number]> = [[66, 50], [68, 60], [76, 67], [88, 70], [100, 67], [109, 59], [111, 49]]

function Cat({ kind, face }: { kind: string; face: Face }) {
  const l = CAT_LOOKS[kind] ?? CAT_LOOKS.cat
  const flushed = face === 'held' || face === 'happy'
  const pt = l.points ?? l.body
  const ptShade = l.points ?? l.shade
  const fl = !!l.fluffy
  return (
    <>
      <g className="pet-tail">
        {l.outline && <path d="M30 66 C12 62 8 42 20 32" stroke={l.outline} strokeWidth={18.5} fill="none" strokeLinecap="round" />}
        <path d="M30 66 C12 62 8 42 20 32" stroke={pt} strokeWidth={fl ? 15 : 9} fill="none" strokeLinecap="round" />
      </g>
      {[
        [32, 'a', pt],
        [46, 'b', ptShade],
        [70, 'b', ptShade],
        [84, 'a', pt],
      ].map(([x, c, f]) => (
        <g key={x as number} className={`pet-leg-${c}`}>
          <rect x={x as number} y={fl ? 76 : 70} width={10} height={fl ? 16 : 22} rx={5} fill={f as string} />
          {l.tux && <rect x={x as number} y={85} width={10} height={7} rx={3.5} fill="#ffffff" />}
        </g>
      ))}
      {l.outline && <ellipse cx={60} cy={67} rx={37.8} ry={20.8} fill={l.outline} />}
      {fl && l.outline && <Fluff fill={l.outline} r={9.8} pts={CAT_FLUFF} />}
      <ellipse cx={60} cy={67} rx={36} ry={19} fill={l.body} />
      {fl && <Fluff fill={l.body} r={8} pts={CAT_FLUFF} />}
      <ellipse cx={l.tux ? 74 : 66} cy={l.tux ? 72 : 74} rx={l.tux ? 18 : 22} ry={l.tux ? 12 : 8} fill={l.belly} />
      {l.stripes && <path d="M44 51 q2 7 0 12 M54 49 q2 7 0 13" stroke={l.stripes} strokeWidth={3} fill="none" strokeLinecap="round" />}
      <g className="pet-head">
        <path d={fl ? 'M70 34 L73 18 L85 27 Z' : 'M68 33 L70 9 L86 24 Z'} fill={pt} stroke={l.outline ?? pt} strokeWidth={l.outline ? 2 : 4} strokeLinejoin="round" />
        <path d={fl ? 'M95 26 L105 17 L106 34 Z' : 'M94 23 L108 9 L108 34 Z'} fill={pt} stroke={l.outline ?? pt} strokeWidth={l.outline ? 2 : 4} strokeLinejoin="round" />
        <path d={fl ? 'M74 30 L75 23 L81 28 Z' : 'M72 28 L73 16 L81 24 Z'} fill="#ffb4c2" />
        <path d={fl ? 'M98 27 L103 22 L103 31 Z' : 'M98 24 L104 17 L104 29 Z'} fill="#ffb4c2" />
        {l.outline && <circle cx={88} cy={44} r={27.8} fill={l.outline} />}
        {fl && l.outline && <Fluff fill={l.outline} r={8.8} pts={CAT_CHEEKS} />}
        <circle cx={88} cy={44} r={fl ? 26 : 24} fill={l.body} />
        {fl && <Fluff fill={l.body} r={7} pts={CAT_CHEEKS} />}
        {l.points && <ellipse cx={89} cy={50} rx={15} ry={13} fill={l.points} opacity={0.9} />}
        {l.tux && (
          <>
            <path d="M89 32 L82 52 L96 52 Z" fill="#fff" />
            <ellipse cx={89} cy={56} rx={14} ry={10} fill="#fff" />
          </>
        )}
        {l.stripes && <path d="M80 23 q3 5 0 9 M88 21 q3 5 0 9" stroke={l.stripes} strokeWidth={2.6} fill="none" strokeLinecap="round" />}
        <Eye x={80} y={44} face={face} side="l" iris={l.iris} line={l.eyeLine} />
        <Eye x={97} y={44} face={face} side="r" iris={l.iris} line={l.eyeLine} />
        <Blush x={75} y={53} show={flushed} />
        <Blush x={103} y={53} show={flushed} />
        <path d={fl ? 'M87 51 L91 51 L89 53.5 Z' : 'M86.5 50 L91.5 50 L89 53 Z'} fill={PINK} />
        {face === 'held' ? (
          <ellipse cx={89} cy={58} rx={3.2} ry={3.6} fill="#c2416b" />
        ) : (
          <path d="M84 55 Q86.5 58.5 89 55 Q91.5 58.5 94 55" stroke={l.mouthLine ?? INK} strokeWidth={1.8} fill="none" strokeLinecap="round" />
        )}
        <path d="M68 50 L58 48 M68 54 L58 56 M110 50 L120 48 M110 54 L120 56" stroke={l.whisker} strokeWidth={1.4} strokeLinecap="round" />
      </g>
    </>
  )
}

/* ------------------------------------- dogs ------------------------------------- */

type Ears = 'up' | 'big' | 'flop' | 'fold' | 'tiny' | 'hair' | 'poodle'
type Tail = 'curl' | 'tight' | 'plume' | 'pom' | 'thin' | 'pompom' | 'hair'
interface DogLook {
  body: string
  shade: string
  white: string
  ears: Ears
  earColor?: string
  tail: Tail
  /** husky: white face with dark cap; pug: dark muzzle */
  mask?: 'husky' | 'pug'
  coat?: 'pom' | 'curly' | 'long'
  iris?: string
  legs?: 'short' | 'long' | 'thin' | 'hidden'
  bow?: string
  socks?: boolean
  outline?: string
}
const DOG_LOOKS: Record<string, DogLook> = {
  dog: { body: '#f2a65a', shade: '#e08d3f', white: '#fff7ec', ears: 'up', earColor: '#e08d3f', tail: 'curl', socks: true },
  'dog-husky': { body: '#8b94a3', shade: '#737c8b', white: '#fbfbfd', ears: 'up', earColor: '#737c8b', tail: 'curl', mask: 'husky', iris: '#5fb8ff', legs: 'long', socks: true },
  'dog-pom': { body: '#f6a23a', shade: '#e48d22', white: '#ffe2b8', ears: 'tiny', tail: 'pom', coat: 'pom', legs: 'hidden' },
  'dog-golden': { body: '#e8b45e', shade: '#d79d43', white: '#f6d9a4', ears: 'flop', earColor: '#d4963c', tail: 'plume', legs: 'long' },
  'dog-pug': { body: '#e6c493', shade: '#d4ad76', white: '#efd6ae', ears: 'fold', earColor: '#3b302a', tail: 'tight', mask: 'pug', legs: 'short' },
  'dog-chihuahua': { body: '#e3b27c', shade: '#cf9a62', white: '#f7e2c6', ears: 'big', earColor: '#cf9a62', tail: 'thin', legs: 'thin' },
  'dog-maltese': { body: '#fffaf4', shade: '#e2d3c2', white: '#ffffff', ears: 'hair', tail: 'hair', coat: 'long', legs: 'short', bow: '#ff8fb8', outline: '#dccbb8' },
  'dog-poodle': { body: '#f0c8a2', shade: '#e2b289', white: '#f8dcc0', ears: 'poodle', tail: 'pompom', coat: 'curly', legs: 'thin' },
}

function DogTail({ l }: { l: DogLook }) {
  switch (l.tail) {
    case 'tight':
      return <path className="pet-tail" d="M28 58 c-9 -2 -10 -13 -3 -14 c6 -1 7 7 1 8" stroke={l.body} strokeWidth={6} fill="none" strokeLinecap="round" />
    case 'plume':
      return (
        <g className="pet-tail">
          <path d="M26 62 C12 62 6 52 6 40" stroke={l.body} strokeWidth={9} fill="none" strokeLinecap="round" />
          <path d="M24 66 C12 66 2 58 2 46" stroke={l.white} strokeWidth={5} fill="none" strokeLinecap="round" opacity={0.9} />
        </g>
      )
    case 'pom':
      return (
        <g className="pet-tail">
          <Fluff fill={l.shade} r={9} pts={[[28, 46], [36, 40], [22, 54]]} />
          <Fluff fill={l.body} r={7} pts={[[30, 44], [38, 38]]} />
        </g>
      )
    case 'thin':
      return <path className="pet-tail" d="M28 62 C18 58 16 48 20 40" stroke={l.body} strokeWidth={5} fill="none" strokeLinecap="round" />
    case 'pompom':
      return (
        <g className="pet-tail">
          <path d="M28 60 C22 56 20 50 21 44" stroke={l.body} strokeWidth={5} fill="none" strokeLinecap="round" />
          <Fluff fill={l.body} r={5.5} pts={[[20, 40], [25, 37], [17, 35], [22, 32]]} />
        </g>
      )
    case 'hair':
      return <path className="pet-tail" d="M28 58 C16 50 18 38 28 36 C24 44 28 52 34 54" fill={l.body} stroke={l.outline ?? l.shade} strokeWidth={2} />
    default:
      return (
        <g className="pet-tail">
          <path d="M26 60 C14 56 12 46 20 40" stroke={l.body} strokeWidth={11} fill="none" strokeLinecap="round" />
          <circle cx={20} cy={41} r={5} fill={l.white} />
        </g>
      )
  }
}

function Dog({ kind, face }: { kind: string; face: Face }) {
  const l = DOG_LOOKS[kind] ?? DOG_LOOKS.dog
  const flushed = face === 'held' || face === 'happy'
  const ec = l.earColor ?? l.shade
  const legY = l.legs === 'long' ? 69 : l.legs === 'short' || l.legs === 'hidden' ? 78 : 72
  const legW = l.legs === 'thin' ? 8 : 11
  const legs = [
    [32, 'a', l.body],
    [47, 'b', l.shade],
    [70, 'b', l.shade],
    [84, 'a', l.body],
  ] as const
  const earsBehind = l.ears === 'up' || l.ears === 'big' || l.ears === 'tiny'
  const ears = (() => {
    switch (l.ears) {
      case 'up':
        return (
          <>
            <path d="M68 34 Q66 10 78 12 Q86 20 86 28 Z" fill={ec} />
            <path d="M96 26 Q100 8 110 14 Q112 26 108 36 Z" fill={ec} />
            <path d="M71 30 Q71 17 77 18 Q82 23 82 28 Z" fill="#ffd2a8" />
            <path d="M99 27 Q102 16 107 19 Q108 26 106 32 Z" fill="#ffd2a8" />
          </>
        )
      case 'big':
        return (
          <>
            <path d="M72 36 Q52 6 64 2 Q82 14 86 30 Z" fill={ec} />
            <path d="M96 28 Q104 2 118 4 Q120 24 108 40 Z" fill={ec} />
            <path d="M74 32 Q60 12 66 8 Q78 18 82 30 Z" fill="#ffc6c6" />
            <path d="M99 29 Q106 10 115 9 Q116 24 107 36 Z" fill="#ffc6c6" />
          </>
        )
      case 'tiny':
        return (
          <>
            <path d="M74 30 L76 16 L86 26 Z" fill={l.shade} />
            <path d="M96 24 L106 14 L106 30 Z" fill={l.shade} />
          </>
        )
      case 'flop':
        // near ear hangs from the top of the head, behind the eye
        return <path d="M74 27 Q62 30 62 48 Q62 63 71 65 Q79 62 79 47 Q80 32 74 27 Z" fill={ec} />
      case 'fold':
        return (
          <>
            <path d="M68 32 Q70 24 80 28 Q76 36 70 38 Z" fill={ec} />
            <path d="M100 28 Q108 24 110 32 Q106 36 102 36 Z" fill={ec} />
          </>
        )
      case 'hair':
        return (
          <>
            <path d="M71 34 Q60 52 63 72 Q66 78 71 74 Q75 79 79 70 Q81 52 80 38 Z" fill={l.body} stroke={l.outline ?? l.shade} strokeWidth={2} strokeLinejoin="round" />
            <path d="M68 52 Q68 62 70 70 M74 48 Q74 60 75 70" stroke={l.shade} strokeWidth={1.2} fill="none" />
          </>
        )
      case 'poodle':
        return (
          <>
            <Fluff fill={l.shade} r={7} pts={[[69, 46], [67, 56], [71, 64]]} />
            <Fluff fill={l.body} r={8} pts={[[80, 22], [90, 19], [99, 23]]} />
          </>
        )
    }
  })()
  return (
    <>
      <DogTail l={l} />
      {legs.map(([x, c, f]) => (
        <g key={x} className={`pet-leg-${c}`}>
          <rect x={x} y={legY} width={legW} height={92 - legY} rx={legW / 2} fill={f} />
          {l.socks && <rect x={x} y={85} width={legW} height={7} rx={3.5} fill={l.white} />}
          {l.coat === 'curly' && <circle cx={x + legW / 2} cy={88} r={6} fill={l.body} />}
        </g>
      ))}
      <ellipse cx={60} cy={68} rx={l.coat === 'pom' ? 34 : 38} ry={l.coat === 'pom' ? 22 : 19} fill={l.body} />
      {l.coat === 'pom' && <Fluff fill={l.body} r={9} pts={[[30, 66], [34, 80], [48, 87], [64, 88], [80, 84], [90, 74], [40, 50], [56, 47], [72, 50]]} />}
      {l.coat === 'curly' && <Fluff fill={l.body} r={6} pts={[[34, 58], [44, 52], [56, 50], [68, 52], [80, 60], [86, 70], [74, 80], [58, 84], [42, 82], [30, 72]]} />}
      {l.coat === 'long' && (
        <path
          d="M24 64 Q20 90 30 93 Q37 88 44 93 Q51 88 58 93 Q65 88 72 93 Q79 88 86 93 Q98 90 96 64 Z"
          fill={l.body}
          stroke={l.outline ?? l.shade}
          strokeWidth={2}
          strokeLinejoin="round"
        />
      )}
      {l.coat === 'long' && <path d="M38 74 Q37 82 38 88 M52 76 Q51 84 52 90 M66 76 Q65 84 66 90 M80 74 Q79 82 80 88" stroke={l.shade} strokeWidth={1.3} fill="none" strokeLinecap="round" />}
      {l.coat !== 'long' && <ellipse cx={66} cy={76} rx={25} ry={8} fill={l.white} />}
      <g className="pet-head">
        {earsBehind && ears}
        {/* far floppy ear peeks out from behind the head */}
        {l.ears === 'flop' && <path d="M96 26 Q106 22 110 32 Q112 44 106 48 Q100 44 99 36 Z" fill={l.shade} />}
        {l.outline && <circle cx={88} cy={46} r={25} fill={l.outline} />}
        <circle cx={88} cy={46} r={l.coat === 'pom' ? 21 : 23} fill={l.body} />
        {l.coat === 'pom' && <Fluff fill={l.body} r={8} pts={[[68, 52], [70, 64], [80, 70], [94, 70], [106, 62], [110, 50], [72, 36]]} />}
        {l.coat === 'pom' && <Fluff fill={l.white} r={5.5} pts={[[80, 70], [89, 72], [98, 70]]} />}
        {l.mask === 'husky' ? (
          <>
            <path d="M68 50 Q70 66 88 68 Q106 66 110 50 Q104 42 96 46 Q88 52 82 46 Q74 42 68 50 Z" fill={l.white} />
            <ellipse cx={80} cy={38} rx={3.5} ry={2.4} fill={l.white} />
            <ellipse cx={97} cy={36} rx={3.5} ry={2.4} fill={l.white} />
          </>
        ) : l.mask === 'pug' ? (
          <>
            <ellipse cx={96} cy={55} rx={15} ry={11} fill="#3b302a" />
            <path d="M82 34 Q88 31 94 34 M84 38 Q88 36 92 38" stroke={l.shade} strokeWidth={1.6} fill="none" strokeLinecap="round" />
          </>
        ) : (
          <ellipse cx={95} cy={56} rx={14} ry={10} fill={l.white} />
        )}
        {l.ears === 'up' && !l.mask && <path d="M88 26 Q92 34 96 26" fill={l.white} />}
        {!earsBehind && ears}
        <Eye x={81} y={44} face={face} side="l" iris={l.iris} big={l.ears === 'big' || l.mask === 'pug' ? 1.2 : 1} />
        <Eye x={98} y={42} face={face} side="r" iris={l.iris} big={l.ears === 'big' || l.mask === 'pug' ? 1.2 : 1} />
        <Blush x={76} y={53} show={flushed} />
        <Blush x={106} y={51} show={flushed} />
        <ellipse cx={103} cy={51} rx={4.2} ry={3.2} fill={INK} />
        <path d="M95 57 Q98 60 101 57" stroke={l.mask === 'pug' ? '#1e1814' : INK} strokeWidth={1.8} fill="none" strokeLinecap="round" />
        {(face === 'happy' || face === 'held') && <path d="M96 59 h6 v4 a3 3 0 0 1 -6 0 Z" fill="#ff7a93" />}
        {l.bow && (
          <g>
            <path d="M84 22 L76 16 L76 28 Z M84 22 L92 16 L92 28 Z" fill={l.bow} />
            <circle cx={84} cy={22} r={3} fill="#ff5f9a" />
          </g>
        )}
      </g>
    </>
  )
}

/* ------------------------------------- birds ------------------------------------ */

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

function Penguin({ face }: { face: Face }) {
  const flushed = face === 'held' || face === 'happy'
  return (
    <>
      <g className="pet-leg-a">
        <ellipse cx={54} cy={92} rx={8} ry={3.6} fill="#ff9f1c" />
      </g>
      <g className="pet-leg-b">
        <ellipse cx={72} cy={92} rx={8} ry={3.6} fill="#f08a00" />
      </g>
      <ellipse cx={62} cy={56} rx={29} ry={36} fill="#2b3140" />
      <ellipse className="pet-wing" cx={38} cy={60} rx={7} ry={19} fill="#232836" transform="rotate(12 38 60)" />
      <ellipse cx={67} cy={64} rx={20} ry={26} fill="#ffffff" />
      <g className="pet-head">
        <path d="M54 38 Q56 24 68 26 Q74 22 82 26 Q90 32 86 44 Q80 52 68 50 Q56 50 54 38 Z" fill="#ffffff" />
        <Eye x={64} y={37} face={face} side="l" />
        <Eye x={78} y={36} face={face} side="r" />
        <Blush x={60} y={45} show={flushed} />
        <Blush x={84} y={44} show={flushed} />
        <path d={face === 'held' ? 'M80 42 L94 39 L88 44 L94 49 L80 47 Z' : 'M80 42 L93 45 L80 48 Z'} fill="#ffb02e" stroke="#ffb02e" strokeWidth={2} strokeLinejoin="round" />
      </g>
    </>
  )
}

export function PetSprite({ kind, face }: { kind: PetKind | string; face: Face }) {
  const sp = breedOf(kind).species
  return (
    <svg viewBox="0 0 122 100" width="100%" height="100%" aria-hidden overflow="visible">
      {sp === 'cat' ? <Cat kind={kind} face={face} /> : sp === 'dog' ? <Dog kind={kind} face={face} /> : sp === 'penguin' ? <Penguin face={face} /> : <Goose face={face} />}
    </svg>
  )
}
