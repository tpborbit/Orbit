// Notebooks that are open (or were left) while their file is still coming in: what the iPad's editor says over the blank page.
export type ImportState = {
  /** the file's name */
  name: string
  /** what is happening now */
  words: string
  /** how far, 0…1 (not given: not known) */
  part?: number
  /** it didn't work: why */
  failed?: string
}

const coming = new Map<string, ImportState>()
export const importingNow = (docId: string) => coming.get(docId)
export const isImporting = (docId: string) => coming.has(docId)

/** null: it's done (quiet: the pages themselves tell the open notebook) */
export function setImporting(docId: string, s: ImportState | null, quiet = false) {
  if (s) coming.set(docId, s)
  else coming.delete(docId)
  if (!quiet && typeof window !== 'undefined') window.dispatchEvent(new CustomEvent('orbit:doc-importing', { detail: { docId } }))
}
