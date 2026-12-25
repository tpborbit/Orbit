import type { Transaction } from 'dexie'

/** This device's copy taken off (another account starts empty here): not something the person deleted, so a sync
 *  folder isn't told to delete it for the other devices. */
export const wipeTx = new WeakSet<Transaction>()
