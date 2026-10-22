/* Where the editor toolbar sits: top / bottom / left / right — remembered per device. */
import { create } from 'zustand'

export type ToolbarSide = 'top' | 'bottom' | 'left' | 'right'
const KEY = 'orbit-toolbar-side'

function load(): ToolbarSide {
  try {
    const v = localStorage.getItem(KEY)
    return v === 'bottom' || v === 'left' || v === 'right' ? v : 'top'
  } catch {
    return 'top'
  }
}

export const useToolbarSide = create<{ side: ToolbarSide; setSide: (s: ToolbarSide) => void }>((set) => ({
  side: load(),
  setSide: (side) => {
    try {
      localStorage.setItem(KEY, side)
    } catch {
      /* ignore */
    }
    set({ side })
  },
}))

export const SIDE_LABEL: Record<ToolbarSide, string> = { top: 'Top', bottom: 'Bottom', left: 'Left', right: 'Right' }

/** nearest screen side to a point inside a box */
export function nearestSide(x: number, y: number, box: DOMRect): ToolbarSide {
  const d: Array<[ToolbarSide, number]> = [
    ['top', (y - box.top) / box.height],
    ['bottom', (box.bottom - y) / box.height],
    ['left', (x - box.left) / box.width],
    ['right', (box.right - x) / box.width],
  ]
  return d.sort((a, b) => a[1] - b[1])[0][0]
}
