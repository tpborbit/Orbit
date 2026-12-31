import { beforeEach, expect, test, vi } from 'vitest'
import { heldBack, notebooksInCloud, onHeldChange, setCloudRoom, setNotebooksInCloud } from './held'

const kept = new Map<string, string>()
vi.stubGlobal('localStorage', { getItem: (k: string) => kept.get(k) ?? null, setItem: (k: string, v: string) => void kept.set(k, v), removeItem: (k: string) => void kept.delete(k) })
beforeEach(() => kept.clear())

test('without room in the cloud only the small things go up', () => {
  const told = vi.fn()
  const off = onHeldChange(told)
  setCloudRoom(0)
  expect(heldBack('canvasObjects')).toBe(true)
  expect(heldBack('tasks')).toBe(false)
  setCloudRoom(0)
  expect(told).toHaveBeenCalledTimes(1)
  // a plan was bought: they go
  setCloudRoom(20)
  expect(heldBack('canvasObjects')).toBe(false)
  expect(told).toHaveBeenCalledTimes(2)
  off()
})
test('a plan doesn’t undo the choice of one’s own storage', () => {
  setNotebooksInCloud(false)
  setCloudRoom(20)
  expect(notebooksInCloud()).toBe(false)
  setCloudRoom(0)
  setNotebooksInCloud(true)
  expect(notebooksInCloud()).toBe(false)
  setCloudRoom(20)
  expect(notebooksInCloud()).toBe(true)
})
