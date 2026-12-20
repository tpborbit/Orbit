import { describe, expect, it } from 'vitest'
import { parseTaskEntry } from './quickEntry'
import { daysUntil } from '../studyPlan/studyPlan'

// Monday 21 Dec 2026, 10:00
const now = new Date(2026, 11, 21, 10, 0)

describe('quick entry', () => {
  it('reads English dates and times', () => {
    expect(parseTaskEntry('lab report fri 3pm', now)).toEqual({ title: 'lab report', dueDate: '2026-12-25', dueTime: '15:00' })
    expect(parseTaskEntry('essay 20 jan', now)).toMatchObject({ title: 'essay', dueDate: '2027-01-20' })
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

describe('exam countdown', () => {
  it('counts whole days', () => {
    expect(daysUntil('2026-12-21', now)).toBe(0)
    expect(daysUntil('2027-01-15', now)).toBe(25)
    expect(daysUntil('2026-12-20', now)).toBe(-1)
  })
})
