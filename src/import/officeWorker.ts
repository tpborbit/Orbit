/** Word and PowerPoint files → PDF, in a worker of its own: the page stays quick, and its memory is given back after.
 *  The reading and drawing is WebAssembly in public/office (see native/office/README.md). */
const FONTS = ['Caladea-Bold', 'Caladea-BoldItalic', 'Caladea-Italic', 'Caladea-Regular', 'Carlito-Bold', 'Carlito-BoldItalic', 'Carlito-Italic', 'Carlito-Regular', 'LiberationMono-Bold', 'LiberationMono-Regular', 'LiberationSans-Bold', 'LiberationSans-BoldItalic', 'LiberationSans-Italic', 'LiberationSans-Regular', 'LiberationSerif-Bold', 'LiberationSerif-BoldItalic', 'LiberationSerif-Italic', 'LiberationSerif-Regular', 'NotoSansThai-Bold', 'NotoSansThai-Regular', 'SamutSarabun-Bold', 'SamutSarabun-BoldItalic', 'SamutSarabun-Italic', 'SamutSarabun-Regular', 'SamutSarabunPSK-Bold', 'SamutSarabunPSK-BoldItalic', 'SamutSarabunPSK-Italic', 'SamutSarabunPSK-Regular']

/** raise it when public/office is built again: browsers keep the files by address */
const V = '?v=1'

interface Engine {
  default(o: { module_or_path: Promise<Response> | Response | ArrayBuffer }): Promise<unknown>
  font(bytes: Uint8Array): number
  toPdf(name: string, bytes: Uint8Array): Uint8Array
}

self.onmessage = async (e: MessageEvent<{ base: string; kind: 'word' | 'slides'; name: string; bytes: ArrayBuffer }>) => {
  const { base, kind, name, bytes } = e.data
  try {
    const get = async (f: string) => {
      const r = await fetch(base + f + V)
      if (!r.ok) throw new Error('offline')
      return r.arrayBuffer()
    }
    const [engine, wasm, ...fonts] = await Promise.all([
      import(/* @vite-ignore */ `${base}samut_${kind}.js${V}`) as Promise<Engine>,
      get(`samut_${kind}.wasm`),
      ...FONTS.map((f) => get(`fonts/${f}.ttf`)),
    ]).catch(() => {
      throw new Error('offline')
    })
    await engine.default({ module_or_path: wasm as ArrayBuffer })
    for (const f of fonts) engine.font(new Uint8Array(f as ArrayBuffer))
    const pdf = engine.toPdf(name, new Uint8Array(bytes))
    self.postMessage({ pdf }, { transfer: [pdf.buffer as ArrayBuffer] })
  } catch (err) {
    self.postMessage({ error: err instanceof Error ? err.message : String(err) })
  }
}
