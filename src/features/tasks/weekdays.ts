/** Monday first; the numbers are the saved ones (0 = Sunday) */
export const WEEK: Array<[number, string, string]> = [
  [1, 'Mon', 'Monday'],
  [2, 'Tue', 'Tuesday'],
  [3, 'Wed', 'Wednesday'],
  [4, 'Thu', 'Thursday'],
  [5, 'Fri', 'Friday'],
  [6, 'Sat', 'Saturday'],
  [0, 'Sun', 'Sunday'],
]
/** [1,4] → "Mon, Thu" */
export const weekdayNames = (days: number[]) =>
  WEEK.filter(([n]) => days.includes(n))
    .map(([, s]) => s)
    .join(', ')
