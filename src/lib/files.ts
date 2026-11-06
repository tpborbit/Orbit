import { db } from '../db/db'
import { newId, nowIso } from './util'

export const MAX_IMAGE_BYTES = 25 * 1024 * 1024
const IMAGE_TYPES = ['image/png', 'image/jpeg', 'image/gif', 'image/webp', 'image/heic', 'image/heif', 'image/avif', 'image/svg+xml']

/** Validate and store an image, returning its id and natural size. */
export async function storeImage(file: File | Blob, name = 'image') {
  if (!file.type.startsWith('image/') || (!IMAGE_TYPES.includes(file.type) && !file.type.startsWith('image/'))) {
    throw new Error('Only image files can be added here.')
  }
  if (file.size > MAX_IMAGE_BYTES) throw new Error('Images must be 25 MB or smaller.')
  const url = URL.createObjectURL(file)
  try {
    const img = new Image()
    img.src = url
    await img.decode().catch(() => {
      throw new Error('This image format is not supported by your browser.')
    })
    const id = newId()
    await db.files.add({ id, name: (file as File).name ?? name, type: file.type, size: file.size, blob: file, createdAt: nowIso() })
    return { id, width: img.naturalWidth || 400, height: img.naturalHeight || 300 }
  } finally {
    URL.revokeObjectURL(url)
  }
}

export function pickFile(accept: string, multiple = false, capture?: 'environment' | 'user'): Promise<File[]> {
  return new Promise((resolve) => {
    const input = document.createElement('input')
    input.type = 'file'
    input.accept = accept
    input.multiple = multiple
    if (capture) input.setAttribute('capture', capture)
    input.style.display = 'none'
    document.body.appendChild(input)
    input.onchange = () => {
      resolve([...(input.files ?? [])])
      input.remove()
    }
    // 'cancel' is supported by current Safari/Chrome. (No focus-based fallback: iPad can
    // take seconds to copy a large file from iCloud before 'change' fires.)
    input.addEventListener('cancel', () => {
      resolve([])
      input.remove()
    })
    input.click()
  })
}
