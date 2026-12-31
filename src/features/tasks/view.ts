/* What Tasks is showing, so Today's numbers and the next-exam pill can open it there. */
import { create } from 'zustand'

export type TaskFilterKey = 'today' | 'upcoming' | 'nodate' | 'overdue' | 'open' | 'done'
export const useTasksView = create<{ filter: TaskFilterKey; project: string; exam: string | null }>(() => ({ filter: 'today', project: '', exam: null }))
