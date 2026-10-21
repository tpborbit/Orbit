/* Remembers the last screen you were on before opening a document or board,
 * so the editor's Back button returns there (e.g. the folder you opened it from). */
let last: string | null = null
const isEditor = (path: string) => path.startsWith('/doc/') || path.startsWith('/board/')

export function noteRoute(pathname: string, search: string) {
  if (!isEditor(pathname)) last = pathname + search
}
/** where Back should go; `fallback` if the editor was opened directly (link, reload) */
export const backTarget = (fallback: string) => last ?? fallback
