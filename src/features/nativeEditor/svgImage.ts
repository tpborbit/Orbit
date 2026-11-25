/* An SVG drawing as a loaded picture, the way that also works in the iPad app's WebKit: a data: URL
 * (not a blob: URL) and the load event (WebKit's img.decode() can reject for SVG). */
export function loadSvg(svg: string): Promise<HTMLImageElement> {
  return new Promise((resolve, reject) => {
    const img = new Image()
    const t = setTimeout(() => reject(new Error('The drawing took too long to load')), 8000)
    img.onload = () => {
      clearTimeout(t)
      // WebKit can report "loaded" a moment before an SVG is ready to draw
      requestAnimationFrame(() => resolve(img))
    }
    img.onerror = () => {
      clearTimeout(t)
      reject(new Error('The drawing could not be loaded'))
    }
    img.src = 'data:image/svg+xml;charset=utf-8,' + encodeURIComponent(svg)
  })
}
