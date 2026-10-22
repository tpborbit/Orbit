/** Fired by the focus timer (stores/focus): desk pets congratulate / encourage. */
export type PetCheer = 'focus-done' | 'break-done'
export function petCheer(kind: PetCheer) {
  window.dispatchEvent(new CustomEvent<PetCheer>('orbit:pet-cheer', { detail: kind }))
}
