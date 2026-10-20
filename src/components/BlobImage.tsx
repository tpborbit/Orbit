import { useEffect, useState, type ImgHTMLAttributes } from 'react'

/** <img> for a Blob, managing the object URL lifecycle. */
export function BlobImage({ blob, ...rest }: { blob: Blob | undefined | null } & ImgHTMLAttributes<HTMLImageElement>) {
  const [url, setUrl] = useState<string | null>(null)
  useEffect(() => {
    if (!blob) {
      setUrl(null)
      return
    }
    const u = URL.createObjectURL(blob)
    setUrl(u)
    return () => URL.revokeObjectURL(u)
  }, [blob])
  if (!url) return null
  return <img src={url} draggable={false} {...rest} />
}
