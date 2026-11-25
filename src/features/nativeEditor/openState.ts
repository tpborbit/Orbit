/* Whether the iPad's native editor is open: the web's own Study With Me player steps aside then (the
 * native editor plays the video itself), so the sound never plays twice. */
import { create } from 'zustand'

export const useNativeEditorOpen = create<{ open: boolean }>(() => ({ open: false }))
