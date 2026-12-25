import { describe, expect, it } from 'vitest'
import { parseTaskEntry } from './quickEntry'
import { daysUntil, spreadStudyDays } from '../studyPlan/studyPlan'

// Monday 21 Dec 2026, 10:00
const now = new Date(2026, 11, 21, 10, 0)

describe('quick entry', () => {
  it('reads English dates and times', () => {
    expect(parseTaskEntry('lab report fri 3pm', now)).toEqual({ title: 'lab report', dueDate: '2026-12-25', dueTime: '15:00' })
    expect(parseTaskEntry('essay 20 jan', now)).toMatchObject({ title: 'essay', dueDate: '2027-01-20' })
  })
  it('reads "in N days / weeks", English and Thai', () => {
    expect(parseTaskEntry('Anatomy midterm in 3 days', now)).toMatchObject({ title: 'Anatomy midterm', dueDate: '2026-12-24' })
    expect(parseTaskEntry('pharm final in two weeks', now)).toMatchObject({ title: 'pharm final', dueDate: '2027-01-04' })
    expect(parseTaskEntry('quiz in a week', now)).toMatchObject({ title: 'quiz', dueDate: '2026-12-28' })
    expect(parseTaskEntry('สอบเภสัชอีก 12 วัน', now)).toMatchObject({ title: 'สอบเภสัช', dueDate: '2027-01-02' })
    expect(parseTaskEntry('สอบอีก 2 สัปดาห์', now)).toMatchObject({ title: 'สอบ', dueDate: '2027-01-04' })
    expect(parseTaskEntry('read chapter in the library', now)).toMatchObject({ title: 'read chapter in the library', dueDate: undefined })
  })
  it('reads Thai words for days', () => {
    expect(parseTaskEntry('ส่งรายงานพรุ่งนี้', now)).toMatchObject({ title: 'ส่งรายงาน', dueDate: '2026-12-22' })
    expect(parseTaskEntry('ติว สัปดาห์หน้า', now)).toMatchObject({ title: 'ติว', dueDate: '2026-12-28' })
    expect(parseTaskEntry('อ่านหนังสือวันนี้', now)).toMatchObject({ title: 'อ่านหนังสือ', dueDate: '2026-12-21' })
    expect(parseTaskEntry('แล็บ มะรืนนี้', now)).toMatchObject({ title: 'แล็บ', dueDate: '2026-12-23' })
    expect(parseTaskEntry('นัดอาจารย์วันศุกร์', now)).toMatchObject({ title: 'นัดอาจารย์', dueDate: '2026-12-25' })
  })
  it('reads Thai months, Buddhist years and times', () => {
    expect(parseTaskEntry('สอบเภสัช 15 ม.ค.', now)).toMatchObject({ title: 'สอบเภสัช', dueDate: '2027-01-15' })
    expect(parseTaskEntry('สอบ pharm 3 กุมภาพันธ์ 2570', now)).toMatchObject({ title: 'สอบ pharm', dueDate: '2027-02-03' })
    expect(parseTaskEntry('ประชุม พรุ่งนี้ 15.30 น.', now)).toEqual({ title: 'ประชุม', dueDate: '2026-12-22', dueTime: '15:30' })
  })
  it('leaves other text alone', () => {
    expect(parseTaskEntry('อ่านบทที่ 3', now)).toEqual({ title: 'อ่านบทที่ 3', dueDate: undefined, dueTime: undefined })
  })
})

describe('repeats on weekdays', () => {
  const weekly = (days: number[]) => ({ freq: 'weekly', interval: 1, days })
  it('reads English and Thai lists of days', () => {
    expect(parseTaskEntry('gym every mon thu', now)).toEqual({ title: 'gym', dueDate: '2026-12-21', recurrence: weekly([1, 4]) })
    expect(parseTaskEntry('gym every Thursday, Saturday and sun 6pm', now)).toEqual({ title: 'gym', dueDate: '2026-12-24', dueTime: '18:00', recurrence: weekly([0, 4, 6]) })
    expect(parseTaskEntry('ว่ายน้ำ ทุกวันจันทร์ พฤหัส', now)).toEqual({ title: 'ว่ายน้ำ', dueDate: '2026-12-21', recurrence: weekly([1, 4]) })
    expect(parseTaskEntry('ซ้อมทุกวันอังคารและวันพฤหัสบดี', now)).toMatchObject({ title: 'ซ้อม', dueDate: '2026-12-22', recurrence: weekly([2, 4]) })
  })
  it('starts next time when today’s time has passed', () => {
    expect(parseTaskEntry('meds every mon thu 9am', now)).toMatchObject({ dueDate: '2026-12-24' })
  })
  it('leaves other "every" and ranges alone', () => {
    for (const text of ['review every chapter', 'every month report', 'ออกกำลังกายทุกวัน', 'ประชุมทุกอาทิตย์', 'gym every mon-fri', 'gym every mon to fri', 'เรียนทุกวันจันทร์ถึงศุกร์', 'เรียนทุกวันพฤหัสบดีถึงเสาร์'])
      expect(parseTaskEntry(text, now).recurrence).toBeUndefined()
  })
})

describe('exam countdown', () => {
  it('counts whole days', () => {
    expect(daysUntil('2026-12-21', now)).toBe(0)
    expect(daysUntil('2027-01-15', now)).toBe(25)
    expect(daysUntil('2026-12-20', now)).toBe(-1)
  })
})

describe('exam study plan', () => {
  it('spreads notebooks from tomorrow to two days before, revising the day before', () => {
    // exam 31 Dec: tomorrow 22 … 29 is 8 days; 4 notebooks → every 2 days; revise 30
    expect(spreadStudyDays(4, '2026-12-31', now)).toEqual({ days: ['2026-12-22', '2026-12-24', '2026-12-26', '2026-12-28'], revise: '2026-12-30' })
    // short on days: several a day
    expect(spreadStudyDays(3, '2026-12-24', now).days).toEqual(['2026-12-22', '2026-12-22', '2026-12-22'])
    // the exam tomorrow: study today… tomorrow, no revise day
    expect(spreadStudyDays(2, '2026-12-22', now)).toEqual({ days: ['2026-12-22', '2026-12-22'], revise: undefined })
  })
})
