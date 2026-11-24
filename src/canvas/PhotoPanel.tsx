/* Image tool in the iPad app (like Goodnotes): a panel by the image button with your recent
 * photos — tap one to put it on the page — plus Camera and Files. */
import { Camera, FolderOpen, Images, Loader2 } from 'lucide-react'
import { useEffect, useState } from 'react'
import { GlassButton, GlassPopover, toast } from '../components/glass'
import { pickFile } from '../lib/files'
import { photoFile, recentPhotos, type PhotoStatus, type RecentPhoto } from '../native'

export function PhotoPanel({ open, anchor, onClose, onImage }: { open: boolean; anchor: HTMLElement | null; onClose: () => void; onImage: (f: File) => Promise<void> }) {
  const [state, setState] = useState<{ status: PhotoStatus | 'loading'; photos: RecentPhoto[] }>({ status: 'loading', photos: [] })
  const [busy, setBusy] = useState<string | null>(null)

  useEffect(() => {
    if (!open) return
    let live = true
    setState((s) => ({ ...s, status: s.photos.length ? s.status : 'loading' }))
    recentPhotos(90)
      .then((r) => live && setState(r))
      .catch(() => live && setState({ status: 'denied', photos: [] }))
    return () => {
      live = false
    }
  }, [open])

  const add = async (f: File | undefined) => {
    if (!f) return
    await onImage(f)
    onClose()
  }
  const choose = async (p: RecentPhoto) => {
    if (busy) return
    setBusy(p.id)
    try {
      await add(await photoFile(p.id))
    } catch (e) {
      toast(e instanceof Error ? e.message : 'Couldn’t add that photo.', 'error')
    } finally {
      setBusy(null)
    }
  }
  const camera = async () => add((await pickFile('image/*', false, 'environment'))[0])
  const files = async () => add((await pickFile('image/*'))[0])

  return (
    <GlassPopover open={open} anchor={anchor} onClose={onClose}>
      <div className="flex w-[380px] max-w-[calc(100vw-32px)] flex-col gap-2 p-2" data-testid="photo-panel">
        <div className="flex items-center justify-between px-1 pt-0.5">
          <span className="text-[15px] font-semibold">Photos</span>
          {state.status === 'limited' && <span className="text-[12px] text-[var(--text-2)]">Showing the photos you allowed</span>}
        </div>
        {state.status === 'loading' ? (
          <div className="flex h-[240px] items-center justify-center text-[var(--text-2)]">
            <Loader2 size={22} className="animate-spin" />
          </div>
        ) : state.photos.length ? (
          // square tiles, 4 across, newest first (like the Photos picker in Goodnotes / Notability).
          // The square is made with padding, not aspect-ratio: Safari shrinks aspect-ratio rows
          // inside a scrolling grid until the photos overlap.
          <div className="grid max-h-[372px] grid-cols-4 content-start gap-[3px] overflow-y-auto overscroll-contain rounded-xl" data-testid="photo-grid">
            {state.photos.map((p) => (
              <button
                key={p.id}
                type="button"
                onClick={() => void choose(p)}
                className="relative block h-0 w-full overflow-hidden rounded-[6px] bg-[var(--fill)] pb-[100%] active:opacity-70"
                aria-label="Add this photo"
                data-testid="photo-thumb"
              >
                {p.thumb && <img src={p.thumb} alt="" className="absolute inset-0 h-full w-full object-cover" draggable={false} loading="lazy" decoding="async" />}
                {busy === p.id && (
                  <span className="absolute inset-0 flex items-center justify-center bg-black/30 text-white">
                    <Loader2 size={20} className="animate-spin" />
                  </span>
                )}
              </button>
            ))}
          </div>
        ) : (
          <div className="flex h-[150px] flex-col items-center justify-center gap-1 px-4 text-center text-[14px] text-[var(--text-2)]">
            <Images size={26} />
            {state.status === 'denied'
              ? 'Orbit can’t see your photos. Allow access in Settings → Apps → Orbit → Photos, or pick from Files.'
              : 'No photos yet.'}
          </div>
        )}
        <div className="grid grid-cols-2 gap-1.5">
          <GlassButton size="md" icon={<Camera size={17} />} onClick={() => void camera()} data-testid="photo-camera">
            Camera
          </GlassButton>
          <GlassButton size="md" icon={<FolderOpen size={17} />} onClick={() => void files()} data-testid="photo-files">
            Files
          </GlassButton>
        </div>
      </div>
    </GlassPopover>
  )
}
