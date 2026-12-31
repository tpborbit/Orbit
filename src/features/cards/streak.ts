import { db } from '../../db/db'
import { streak } from '../focusRooms/logic'

/** days in a row with a finished focus session */
export async function focusStreak(): Promise<number> {
  return streak(await db.focusSessions.toArray())
}
