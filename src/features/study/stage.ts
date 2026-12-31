/* Where the Study With Me player is: on the study's big screen (Focus › Study with me) or the small one you can move. */
import { create } from 'zustand'

export const useStage = create<{
  /** the screen's place in the window (null: the small player) */
  rect: { x: number; y: number; w: number; h: number } | null
  playing: boolean
  /** play or pause the player that's there (null: none yet) */
  control: ((c: 'play' | 'pause') => void) | null
}>(() => ({ rect: null, playing: false, control: null }))
