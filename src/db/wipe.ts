import type { Transaction } from 'dexie'

/** This device's copy taken off or put in place whole (another account starts empty here, a backup is restored): not
 *  something the person deleted, so a sync folder isn't told to delete it for the other devices. */
export const wipeTx = new WeakSet<Transaction>()

/** Something in the Recycle Bin removed for good. Its handwriting goes here, but another device may have taken the
 *  notebook out of its bin (or gone on writing in it) meanwhile: there the handwriting stays. */
export const purgeTx = new WeakSet<Transaction>()
