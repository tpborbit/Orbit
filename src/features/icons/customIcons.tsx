/* Custom icons: users can replace sidebar icons, toolbar tool icons, folder icons and
 * document covers with a built-in icon (Orbit's study icons / emoji) or an imported image. */
import { useEffect, useState, type ReactNode } from 'react'
import { IconCropper } from './IconCropper'
import { useLiveQuery } from 'dexie-react-hooks'
import { ImagePlus, RotateCcw } from 'lucide-react'
import { db } from '../../db/db'
import { updateSettings } from '../../db/repo'
import type { IconChoice } from '../../db/types'
import { BlobImage } from '../../components/BlobImage'
import { GlassButton, GlassDialog, toast } from '../../components/glass'
import { useSettings } from '../../stores/settings'
import { pickFile, storeImage } from '../../lib/files'
import { cx } from '../../lib/util'
import { PACKS, svgDataUrl, type BuiltInSticker } from '../stickers/packs'

const ICON_PACKS = PACKS.filter((p) => p.id === 'icons' || p.id === 'emoji')
export const BUILTIN = new Map<string, BuiltInSticker>(ICON_PACKS.flatMap((p) => p.items.map((i) => [i.id, i] as const)))

/** Draw an icon choice at a given size (square). */
export function IconView({ choice, size, className, fit = 'contain' }: { choice: IconChoice; size: number | string; className?: string; fit?: 'contain' | 'cover' }) {
  const file = useLiveQuery(() => (choice.kind === 'image' ? db.files.get(choice.fileId) : undefined), [choice.kind === 'image' ? choice.fileId : ''])
  const box = { width: size, height: size }
  if (choice.kind === 'builtin') {
    const b = BUILTIN.get(choice.id)
    if (!b) return <span style={box} className={className} />
    if (b.emoji)
      // drawn as SVG text so it scales to any box (px or %)
      return (
        <svg viewBox="0 0 100 100" style={box} className={className} aria-hidden>
          <text x="50" y="54" textAnchor="middle" dominantBaseline="middle" fontSize="86">
            {b.emoji}
          </text>
        </svg>
      )
    return <img src={svgDataUrl(b.svg!)} alt="" style={box} className={cx('object-contain', className)} draggable={false} />
  }
  // icons cropped to a shape already have it baked in; older imports get rounded corners
  return <BlobImage blob={file?.blob} alt="" style={box} className={cx(fit === 'cover' && !choice.shape ? 'object-cover' : 'object-contain', !choice.shape && 'rounded-[22%]', className)} />
}

/** An app icon (sidebar item, toolbar tool) the user may have customised. */
export function CustomIcon({ k, size, fallback }: { k: string; size: number; fallback: ReactNode }) {
  const choice = useSettings().customIcons?.[k]
  if (!choice) return <>{fallback}</>
  return <IconView choice={choice} size={size + 2} className="shrink-0" />
}

/** Save or clear an app icon override ("nav:/tasks", "tool:pen"). */
export async function setCustomIcon(k: string, choice: IconChoice | undefined) {
  const s = await db.settings.get('settings')
  const next = { ...(s?.customIcons ?? {}) }
  if (choice) next[k] = choice
  else delete next[k]
  await updateSettings({ customIcons: next })
}

/** Pick an image file for an icon. GIFs are used as they are (keeping their animation);
 *  everything else goes to the shape cropper first. */
async function pickIconFile(): Promise<File | null> {
  const [f] = await pickFile('image/png,image/jpeg,image/gif,image/webp,image/heic,image/svg+xml')
  return f ?? null
}

/** Pick an image and store a small copy for use as an icon (GIFs keep their animation). */
export async function importIconImage(file?: File): Promise<IconChoice | null> {
  const f = file ?? (await pickIconFile())
  if (!f) return null
  try {
    const blob = f.type === 'image/gif' || f.type === 'image/svg+xml' ? f : await downscale(f, 512)
    const img = await storeImage(blob, f.name || 'icon')
    return { kind: 'image', fileId: img.id }
  } catch (e) {
    toast(e instanceof Error ? e.message : 'Couldn’t use that image.', 'error')
    return null
  }
}

async function downscale(file: Blob, max: number): Promise<Blob> {
  const url = URL.createObjectURL(file)
  try {
    const img = new Image()
    img.src = url
    await img.decode()
    const k = Math.min(1, max / Math.max(img.naturalWidth, img.naturalHeight))
    if (k === 1 && file.size < 400_000) return file
    const c = document.createElement('canvas')
    c.width = Math.max(1, Math.round(img.naturalWidth * k))
    c.height = Math.max(1, Math.round(img.naturalHeight * k))
    c.getContext('2d')!.drawImage(img, 0, 0, c.width, c.height)
    return await new Promise<Blob>((res) => c.toBlob((b) => res(b ?? file), 'image/png'))
  } finally {
    URL.revokeObjectURL(url)
  }
}

/** Choose an icon: built-in icons and emoji, import your own image, or reset to the default. */
export function IconPickerDialog({
  open,
  title,
  current,
  onPick,
  onClose,
  resetLabel = 'Use default',
  shapes = true,
}: {
  open: boolean
  title: string
  current?: IconChoice
  onPick: (choice: IconChoice | undefined) => void
  onClose: () => void
  resetLabel?: string
  /** offer to crop an imported image to a shape (icons); covers keep the whole picture */
  shapes?: boolean
}) {
  const [pack, setPack] = useState(ICON_PACKS[0].id)
  /** an imported image being cropped to a shape */
  const [cropping, setCropping] = useState<File | null>(null)
  useEffect(() => {
    if (!open) setCropping(null)
  }, [open])
  const p = ICON_PACKS.find((x) => x.id === pack)!
  const pick = (c: IconChoice | undefined) => {
    onPick(c)
    onClose()
  }
  return (
    <GlassDialog open={open} onClose={onClose} title={cropping ? 'Crop your icon' : title} width={520}>
      {cropping ? (
        <IconCropper
          blob={cropping}
          onCancel={() => setCropping(null)}
          onDone={async (png, shape) => {
            try {
              const img = await storeImage(png, cropping.name || 'icon')
              setCropping(null)
              pick({ kind: 'image', fileId: img.id, shape })
            } catch (e) {
              toast(e instanceof Error ? e.message : 'Couldn’t use that image.', 'error')
            }
          }}
        />
      ) : (
      <>
      <div className="mb-3 flex flex-wrap items-center gap-2" data-testid="icon-picker">
        <GlassButton
          variant="primary"
          size="sm"
          icon={<ImagePlus size={16} />}
          data-testid="icon-import"
          onClick={async () => {
            const f = await pickIconFile()
            if (!f) return
            if (f.type === 'image/gif' || !shapes) {
              const c = await importIconImage(f) // keep the animation
              if (c) pick(c)
            } else setCropping(f)
          }}
        >
          Import image…
        </GlassButton>
        <GlassButton size="sm" variant="glass" icon={<RotateCcw size={15} />} disabled={!current} onClick={() => pick(undefined)} data-testid="icon-reset">
          {resetLabel}
        </GlassButton>
        {current && (
          <span className="ml-auto flex items-center gap-2 text-[12px] text-[var(--text-2)]">
            Now <IconView choice={current} size={28} />
          </span>
        )}
      </div>
      <div className="no-scrollbar mb-3 flex gap-1.5 overflow-x-auto pb-1">
        {ICON_PACKS.map((x) => (
          <button
            key={x.id}
            onClick={() => setPack(x.id)}
            aria-pressed={pack === x.id}
            className={cx('glass-control h-9 shrink-0 rounded-full border px-3.5 text-[13px] font-medium', pack === x.id ? 'border-transparent bg-[var(--accent)] text-[var(--on-accent)]' : 'hairline')}
          >
            {x.name}
          </button>
        ))}
      </div>
      <div className="grid grid-cols-[repeat(auto-fill,minmax(56px,1fr))] gap-2">
        {p.items.map((it) => {
          const on = current?.kind === 'builtin' && current.id === it.id
          return (
            <button
              key={it.id}
              aria-label={`Icon ${it.name}`}
              aria-pressed={on}
              data-testid="builtin-icon"
              onClick={() => pick({ kind: 'builtin', id: it.id })}
              className={cx('glass-control flex aspect-square items-center justify-center rounded-[14px] p-2', on && 'ring-2 ring-[var(--accent)]')}
            >
              <IconView choice={{ kind: 'builtin', id: it.id }} size={34} />
            </button>
          )
        })}
      </div>
      </>
      )}
    </GlassDialog>
  )
}
