/**
 * Browser gaps that libraries we use rely on.
 *
 * ReadableStream async iteration (`for await (const x of stream)`) is missing in Safari/iPadOS
 * up to at least 18.x. pdf.js uses it to read a page's text, so without this, PDF text
 * selection and search silently fail on iPad.
 */
type IterableStream = ReadableStream & { [Symbol.asyncIterator]?: () => AsyncIterator<unknown>; values?: () => AsyncIterator<unknown> }

if (typeof ReadableStream !== 'undefined') {
  const proto = ReadableStream.prototype as IterableStream
  if (!proto[Symbol.asyncIterator]) {
    const values = function (this: ReadableStream, opts?: { preventCancel?: boolean }): AsyncIterableIterator<unknown> {
      const reader = this.getReader()
      const it: AsyncIterableIterator<unknown> = {
        async next() {
          const r = await reader.read()
          if (r.done) reader.releaseLock()
          return r.done ? { done: true, value: undefined } : { done: false, value: r.value }
        },
        async return(value?: unknown) {
          if (!opts?.preventCancel) await reader.cancel(value).catch(() => {})
          reader.releaseLock()
          return { done: true, value }
        },
        [Symbol.asyncIterator]() {
          return it
        },
      }
      return it
    }
    Object.defineProperty(proto, 'values', { value: values, writable: true, configurable: true })
    Object.defineProperty(proto, Symbol.asyncIterator, { value: values, writable: true, configurable: true })
  }
}

// Promise.withResolvers: pdf.js needs it, and the web view of an older Android (before 119) or iPadOS (before 17.4)
// doesn't have it; without it, a PDF's words, search and links silently fail.
type Resolvers = { promise: Promise<unknown>; resolve: (v?: unknown) => void; reject: (e?: unknown) => void }
const P = Promise as unknown as { withResolvers?: () => Resolvers }
/** this browser had none of its own (pdf.js then needs a worker that brings one too) */
export const oldPromises = !P.withResolvers
if (!P.withResolvers) {
  Object.defineProperty(Promise, 'withResolvers', {
    configurable: true,
    writable: true,
    value: function withResolvers(this: PromiseConstructor) {
      const out = {} as Resolvers
      out.promise = new this((resolve, reject) => {
        out.resolve = resolve
        out.reject = reject
      })
      return out
    },
  })
}
