import { useEffect, useRef, useState } from 'react'
import type { DocPage, OrbitDocument } from '../db/types'
import { pageFileId, pageThumb } from './pdf'
import { BlobImage } from '../components/BlobImage'

const PAPER: Record<string, string> = { white: '#fff', cream: '#fbf6e9', dark: '#1c1d21', transparent: '#fff' }

/** Lazily rendered page thumbnail (only when scrolled into view). */
export function PageThumb({ doc, page, className }: { doc: OrbitDocument; page: DocPage; className?: string }) {
  const ref = useRef<HTMLDivElement>(null)
  const [visible, setVisible] = useState(false)
  const [blob, setBlob] = useState<Blob | null>(null)
  const [failed, setFailed] = useState(false)
  useEffect(() => {
    const el = ref.current
    if (!el) return
    const io = new IntersectionObserver((e) => e.some((x) => x.isIntersecting) && setVisible(true), { rootMargin: '200px' })
    io.observe(el)
    return () => io.disconnect()
  }, [])
  useEffect(() => {
    const fileId = pageFileId(doc, page)
    if (!visible || page.source.kind !== 'pdf' || !fileId) return
    let alive = true
    pageThumb(doc.id, page.id, fileId, page.source.index).then(
      (b) => alive && setBlob(b),
      () => alive && setFailed(true),
    )
    return () => {
      alive = false
    }
  }, [visible, doc, page])
  const bg = PAPER[doc.paper] ?? '#fff'
  const line = doc.paper === 'dark' ? 'rgba(255,255,255,0.15)' : 'rgba(30,60,120,0.18)'
  const pattern =
    page.source.kind === 'template'
      ? page.source.template === 'lined'
        ? `repeating-linear-gradient(to bottom, transparent 0 9px, ${line} 9px 10px)`
        : page.source.template === 'grid'
          ? `repeating-linear-gradient(to bottom, transparent 0 9px, ${line} 9px 10px), repeating-linear-gradient(to right, transparent 0 9px, ${line} 9px 10px)`
          : page.source.template === 'dotted'
            ? `radial-gradient(${line} 1px, transparent 1.2px) 0 0 / 10px 10px`
            : page.source.template === 'cornell'
              ? // the cue column (30 %), the title line and the summary box (80 %), over ruled lines
                `linear-gradient(to right, transparent calc(30% - 1px), ${line} calc(30% - 1px) 30%, transparent 30%) 0 9% / 100% 71% no-repeat, linear-gradient(to bottom, transparent calc(9% - 1px), ${line} calc(9% - 1px) 9%, transparent 9% calc(80% - 1px), ${line} calc(80% - 1px) 80%, transparent 80%), repeating-linear-gradient(to bottom, transparent 0 9px, ${line} 9px 10px)`
              : 'none'
      : 'none'
  return (
    <div
      ref={ref}
      className={className}
      style={{ aspectRatio: `${page.width} / ${page.height}`, background: pattern !== 'none' ? `${pattern}, ${bg}` : bg }}
    >
      {blob && <BlobImage blob={blob} alt="" className="h-full w-full object-contain" />}
      {failed && <div className="flex h-full items-center justify-center text-[10px] text-[var(--danger)]">!</div>}
    </div>
  )
}
