/**
 * Typed dates in a new task: "lab report fri 3pm", "call mum tomorrow 18:30", "essay 20 dec", "quiz next week".
 * Returns the title without the date words, plus the date (yyyy-MM-dd) and time (HH:mm) found, if any.
 * English day/month names only; anything not understood stays in the title.
 */
const DAYS = ['sun', 'mon', 'tue', 'wed', 'thu', 'fri', 'sat']
const MONTHS = ['jan', 'feb', 'mar', 'apr', 'may', 'jun', 'jul', 'aug', 'sep', 'oct', 'nov', 'dec']
const pad = (n: number) => String(n).padStart(2, '0')
const key = (d: Date) => `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}`

export function parseTaskEntry(input: string, now = new Date()): { title: string; dueDate?: string; dueTime?: string } {
  let text = ` ${input} `
  let dueDate: string | undefined
  let dueTime: string | undefined
  const take = (re: RegExp, fn: (m: RegExpMatchArray) => boolean) => {
    const m = text.match(re)
    if (m && fn(m)) text = text.replace(m[0], ' ')
  }
  const day0 = new Date(now.getFullYear(), now.getMonth(), now.getDate())
  // time: 3pm, 3:30pm, 15:30, at 9
  take(/\s(?:at\s+)?(\d{1,2})(?::(\d{2}))?\s*(am|pm)\s/i, (m) => {
    let h = Number(m[1]) % 12
    if (m[3].toLowerCase() === 'pm') h += 12
    dueTime = `${pad(h)}:${m[2] ?? '00'}`
    return Number(m[1]) <= 12
  })
  if (!dueTime) take(/\s(?:at\s+)?([01]?\d|2[0-3]):([0-5]\d)\s/, (m) => ((dueTime = `${pad(Number(m[1]))}:${m[2]}`), true))
  // dates
  take(/\s(today|tonight)\s/i, () => ((dueDate = key(day0)), true))
  if (!dueDate) take(/\s(tomorrow|tmr|tmrw)\s/i, () => ((dueDate = key(new Date(day0.getTime() + 864e5))), true))
  if (!dueDate) take(/\snext\s+week\s/i, () => ((dueDate = key(new Date(day0.getTime() + 7 * 864e5))), true))
  if (!dueDate)
    take(/\s(?:on\s+|next\s+)?(sun|mon|tue|tues|wed|thu|thur|thurs|fri|sat)(?:day|nesday|urday|sday)?\s/i, (m) => {
      const want = DAYS.indexOf(m[1].toLowerCase().slice(0, 3))
      let diff = (want - day0.getDay() + 7) % 7
      if (diff === 0) diff = 7
      dueDate = key(new Date(day0.getTime() + diff * 864e5))
      return true
    })
  // 20 dec / dec 20 / 20/12
  if (!dueDate)
    take(/\s(\d{1,2})\s+(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*\s/i, (m) => {
      const d = new Date(day0.getFullYear(), MONTHS.indexOf(m[2].toLowerCase()), Number(m[1]))
      if (d < day0) d.setFullYear(d.getFullYear() + 1)
      dueDate = key(d)
      return true
    })
  if (!dueDate)
    take(/\s(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*\s+(\d{1,2})\s/i, (m) => {
      const d = new Date(day0.getFullYear(), MONTHS.indexOf(m[1].toLowerCase()), Number(m[2]))
      if (d < day0) d.setFullYear(d.getFullYear() + 1)
      dueDate = key(d)
      return true
    })
  if (!dueDate)
    take(/\s(\d{1,2})\/(\d{1,2})\s/, (m) => {
      const d = new Date(day0.getFullYear(), Number(m[2]) - 1, Number(m[1]))
      if (isNaN(d.getTime()) || Number(m[2]) > 12) return false
      if (d < day0) d.setFullYear(d.getFullYear() + 1)
      dueDate = key(d)
      return true
    })
  // a time alone means today (or tomorrow if that time has passed)
  if (dueTime && !dueDate) {
    const [h, mi] = dueTime.split(':').map(Number)
    dueDate = key(h * 60 + mi > now.getHours() * 60 + now.getMinutes() ? day0 : new Date(day0.getTime() + 864e5))
  }
  const title = text.replace(/\s+(by|on|at|due)\s*$/i, ' ').replace(/\s+/g, ' ').trim()
  return { title: title || input.trim(), dueDate, dueTime }
}
