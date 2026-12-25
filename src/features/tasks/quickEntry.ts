/**
 * Typed dates in a new task: "lab report fri 3pm", "call mum tomorrow 18:30", "essay 20 dec", "quiz next week".
 * Returns the title without the date words, plus the date (yyyy-MM-dd) and time (HH:mm) found, if any.
 * English and Thai: "สอบเภสัช 15 ม.ค.", "ส่งรายงานพรุ่งนี้ 15.30 น.", "ติวสัปดาห์หน้า", "นัดวันศุกร์".
 * Repeats on weekdays: "gym every mon thu", "ซ้อมทุกวันจันทร์ พฤหัส".
 * Anything not understood stays in the title.
 */
import type { Recurrence } from '../../db/types'

const TH_MONTHS: Array<[RegExp, number]> = [
  [/มกราคม|ม\.ค\.?/, 0], [/กุมภาพันธ์|ก\.พ\.?/, 1], [/มีนาคม|มี\.ค\.?/, 2], [/เมษายน|เม\.ย\.?/, 3],
  [/พฤษภาคม|พ\.ค\.?/, 4], [/มิถุนายน|มิ\.ย\.?/, 5], [/กรกฎาคม|ก\.ค\.?/, 6], [/สิงหาคม|ส\.ค\.?/, 7],
  [/กันยายน|ก\.ย\.?/, 8], [/ตุลาคม|ต\.ค\.?/, 9], [/พฤศจิกายน|พ\.ย\.?/, 10], [/ธันวาคม|ธ\.ค\.?/, 11],
]
const TH_DAYS: Array<[string, number]> = [['อาทิตย์', 0], ['จันทร์', 1], ['อังคาร', 2], ['พุธ', 3], ['พฤหัสบดี', 4], ['พฤหัส', 4], ['ศุกร์', 5], ['เสาร์', 6]]
const DAYS = ['sun', 'mon', 'tue', 'wed', 'thu', 'fri', 'sat']
const EN_DAY = '(?:mon(?:day)?|tue(?:s(?:day)?)?|wed(?:nesday)?|thu(?:r(?:s(?:day)?)?)?|fri(?:day)?|sat(?:urday)?|sun(?:day)?)s?(?![a-z])'
// (a range, "mon to fri", isn't a list of days: it's left as typed)
const EN_EVERY = new RegExp(`\\severy\\s+(${EN_DAY}(?:(?:\\s*(?:,|&|\\+|/|and\\s)\\s*|\\s+)${EN_DAY})*)(?=[\\s,])(?!\\s*(?:-|–|to\\s|until\\s))`, 'i')
const TH_DAY = `(?:${TH_DAYS.map(([name]) => name).join('|')})`
const TH_EVERY = new RegExp(`ทุก\\s*วัน\\s*(${TH_DAY}(?:\\s*(?:,|และ|กับ|\\+|/|&)?\\s*(?:วัน)?${TH_DAY})*)(?!บดี|${TH_DAY}|\\s*(?:-|–|ถึง))`)
const MONTHS = ['jan', 'feb', 'mar', 'apr', 'may', 'jun', 'jul', 'aug', 'sep', 'oct', 'nov', 'dec']
const pad = (n: number) => String(n).padStart(2, '0')
const key = (d: Date) => `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}`

export function parseTaskEntry(input: string, now = new Date()): { title: string; dueDate?: string; dueTime?: string; recurrence?: Recurrence } {
  let text = ` ${input} `
  let dueDate: string | undefined
  let dueTime: string | undefined
  let days: number[] = []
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
  // Thai time: 15.30 น. / 15:30 น. / 9 โมง
  if (!dueTime) take(/\s?(?:เวลา\s*)?([01]?\d|2[0-3])[.:]([0-5]\d)\s*น\.?/, (m) => ((dueTime = `${pad(Number(m[1]))}:${m[2]}`), true))
  // weekly on chosen days (before the dates, which would take the first day name for themselves)
  take(EN_EVERY, (m) => {
    days = (m[1].match(new RegExp(EN_DAY, 'gi')) ?? []).map((d) => DAYS.indexOf(d.toLowerCase().slice(0, 3)))
    return true
  })
  if (!days.length)
    take(TH_EVERY, (m) => {
      days = (m[1].match(new RegExp(TH_DAY, 'g')) ?? []).map((d) => TH_DAYS.find(([name]) => name === d)![1])
      return true
    })
  days = [...new Set(days)].sort((a, b) => a - b)
  // Thai dates (words run together in Thai, so no spaces are needed around them)
  const inDays = (n: number) => key(new Date(day0.getTime() + n * 864e5))
  // in a number of days or weeks: "อีก 3 วัน", "อีก 2 สัปดาห์", "in 3 days", "in a week", "in two weeks"
  take(/อีก\s*(\d{1,3})\s*(วัน|สัปดาห์|อาทิตย์)/, (m) => ((dueDate = inDays(Number(m[1]) * (m[2] === 'วัน' ? 1 : 7))), true))
  if (!dueDate)
    take(/\sin\s+(\d{1,3}|a|an|one|two|three|four|five|six|seven)\s+(days?|weeks?)\s/i, (m) => {
      const words = ['a', 'one', 'two', 'three', 'four', 'five', 'six', 'seven']
      const w = m[1].toLowerCase()
      const n = /^\d+$/.test(w) ? Number(w) : w === 'an' ? 1 : Math.max(1, words.indexOf(w))
      dueDate = inDays(n * (m[2].toLowerCase().startsWith('week') ? 7 : 1))
      return true
    })
  if (!dueDate) take(/(?:อาทิตย์|สัปดาห์)หน้า/, () => ((dueDate = inDays(7)), true))
  if (!dueDate) take(/มะรืน(?:นี้)?/, () => ((dueDate = inDays(2)), true))
  if (!dueDate) take(/พรุ่งนี้/, () => ((dueDate = inDays(1)), true))
  if (!dueDate) take(/(?:วันนี้|คืนนี้)/, () => ((dueDate = inDays(0)), true))
  if (!dueDate)
    for (const [re, mi] of TH_MONTHS) {
      take(new RegExp(`(\\d{1,2})\\s*(?:${re.source})(?:\\s*(25\\d\\d|20\\d\\d))?`), (m) => {
        // a year can be Buddhist (2570) or Common Era (2027)
        const y = m[2] ? (Number(m[2]) > 2400 ? Number(m[2]) - 543 : Number(m[2])) : day0.getFullYear()
        const d = new Date(y, mi, Number(m[1]))
        if (!m[2] && d < day0) d.setFullYear(d.getFullYear() + 1)
        dueDate = key(d)
        return true
      })
      if (dueDate) break
    }
  if (!dueDate)
    for (const [name, want] of TH_DAYS) {
      take(new RegExp(`(?:วัน)?${name}(?:หน้า)?`), () => {
        let diff = (want - day0.getDay() + 7) % 7
        if (diff === 0) diff = 7
        dueDate = inDays(diff)
        return true
      })
      if (dueDate) break
    }
  // dates
  if (!dueDate) take(/\s(today|tonight)\s/i, () => ((dueDate = key(day0)), true))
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
  // a repeat alone starts on its first day from today (not today if the time has passed)
  if (days.length && !dueDate) {
    const passed = !!dueTime && dueTime <= `${pad(now.getHours())}:${pad(now.getMinutes())}`
    for (let i = passed ? 1 : 0; !dueDate; i++) {
      const d = new Date(day0.getFullYear(), day0.getMonth(), day0.getDate() + i)
      if (days.includes(d.getDay())) dueDate = key(d)
    }
  }
  // a time alone means today (or tomorrow if that time has passed)
  if (dueTime && !dueDate) {
    const [h, mi] = dueTime.split(':').map(Number)
    dueDate = key(h * 60 + mi > now.getHours() * 60 + now.getMinutes() ? day0 : new Date(day0.getTime() + 864e5))
  }
  const title = text.replace(/\s+(by|on|at|due)\s*$/i, ' ').replace(/\s+/g, ' ').trim()
  return { title: title || input.trim(), dueDate, dueTime, ...(days.length ? { recurrence: { freq: 'weekly' as const, interval: 1, days } } : {}) }
}
