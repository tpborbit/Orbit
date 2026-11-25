/* In the iPad app the desk pets are native (OrbitPets in Swift): they walk over every screen, the native
 * editor too. This sends them the pets chosen in Settings (Cute mode) as picture frames drawn from the
 * web's own PetArt, and passes on the focus timer's cheers. */
import { useEffect } from 'react'
import { useSettings } from '../../stores/settings'
import { uiStyleOf } from '../../lib/accent'
import { OrbitNative } from '../../native'
import { knownPet, petFrames } from '../nativeEditor/petArt'
import type { PetCheer } from './cheer'

const cache = new Map<string, Awaited<ReturnType<typeof petFrames>>>()

export function NativePets() {
  const s = useSettings()
  const kinds = uiStyleOf(s) === 'cute' ? (s.pets ?? []).filter(knownPet) : []
  const key = kinds.join(',')
  useEffect(() => {
    let alive = true
    void (async () => {
      const pets = []
      for (const k of kinds) {
        try {
          if (!cache.has(k)) cache.set(k, await petFrames(k))
          pets.push(cache.get(k)!)
        } catch (e) {
          console.error('[orbit] pet frames', k, e)
        }
      }
      if (alive) await OrbitNative.petsSet({ json: JSON.stringify({ pets }) }).catch(() => {})
    })()
    return () => {
      alive = false
    }
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [key])
  useEffect(() => {
    const on = (e: Event) => void OrbitNative.petsCheer({ kind: (e as CustomEvent<PetCheer>).detail }).catch(() => {})
    window.addEventListener('orbit:pet-cheer', on)
    return () => window.removeEventListener('orbit:pet-cheer', on)
  }, [])
  return null
}
