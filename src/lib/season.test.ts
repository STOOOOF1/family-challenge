import { describe, expect, it } from 'vitest'
import { addDays, resolveSeasonBoundaries, weekday, type DateKey, type MonthKeyFn } from './season'

function rangesToMonthKey(ranges: Array<{ start: DateKey; end: DateKey; key: string }>): MonthKeyFn {
  return (key) => {
    const found = ranges.find((r) => key >= r.start && key <= r.end)
    if (!found) throw new Error(`تاريخ خارج النطاق: ${key}`)
    return found.key
  }
}

function fakeCalendar(start: DateKey, days: number) {
  const end = addDays(start, days - 1)
  return {
    start,
    end,
    monthKey: rangesToMonthKey([
      { start: addDays(start, -40), end: addDays(start, -1), key: 'M-1' },
      { start, end, key: 'M0' },
      { start: addDays(end, 1), end: addDays(end, 40), key: 'M+1' },
    ]),
  }
}

const cases = [
  { name: 'شهر 29 يومًا يبدأ الأحد', start: '2026-01-04', days: 29, expectedWeeks: 4 },
  { name: 'شهر 30 يومًا يبدأ الأحد', start: '2026-03-01', days: 30, expectedWeeks: 4 },
  { name: 'شهر يبدأ الاثنين', start: '2026-06-01', days: 29, expectedWeeks: 4 },
  { name: 'شهر يبدأ السبت', start: '2026-08-01', days: 30, expectedWeeks: 4 },
  { name: 'شهر 30 يومًا يبدأ الثلاثاء (5 أسابيع)', start: '2026-09-01', days: 30, expectedWeeks: 5 },
]

describe('resolveSeasonBoundaries — قاعدة 4 أيام أو أكثر', () => {
  for (const c of cases) {
    it(c.name, () => {
      expect(weekday(c.start)).toBe(
        { 'الأحد': 0, 'الاثنين': 1, 'السبت': 6, 'الثلاثاء': 2 }[
          c.name.includes('الأحد') ? 'الأحد' : c.name.includes('الاثنين') ? 'الاثنين' : c.name.includes('السبت') ? 'السبت' : 'الثلاثاء'
        ],
      )
      const cal = fakeCalendar(c.start, c.days)
      const s = resolveSeasonBoundaries(addDays(c.start, 10), cal.monthKey)

      expect(s.key).toBe('M0')
      expect(weekday(s.start)).toBe(0)
      expect(weekday(s.end)).toBe(6)
      expect(s.weeks).toHaveLength(c.expectedWeeks)
      expect(s.end).toBe(addDays(s.weeks[s.weeks.length - 1], 6))
      // أول وآخر أسبوع لهما 4 أيام على الأقل من الشهر
      const countInMonth = (ws: DateKey) =>
        Array.from({ length: 7 }, (_, i) => addDays(ws, i)).filter((d) => cal.monthKey(d) === 'M0').length
      expect(countInMonth(s.weeks[0])).toBeGreaterThanOrEqual(4)
      expect(countInMonth(s.weeks[s.weeks.length - 1])).toBeGreaterThanOrEqual(4)
    })
  }

  it('يبدأ وينتهي على حدود أسبوع حتى مع شهر 29 يومًا', () => {
    const cal = fakeCalendar('2026-01-04', 29)
    const s = resolveSeasonBoundaries(cal.start, cal.monthKey)
    expect(s.start).toBe('2026-01-04')
    expect(s.end).toBe('2026-01-31')
  })

  it('اسم الشهر الهجري يظهر مرة واحدة بالأرقام اللاتينية', () => {
    const cal = fakeCalendar('2026-01-04', 29)
    const s = resolveSeasonBoundaries(cal.start, cal.monthKey)
    expect(s.label).not.toContain('-')
    expect(s.label).toMatch(/^[^0-9]+ [0-9]{4}$/)
    expect(/[\u0660-\u0669\u06f0-\u06f9]/.test(s.label)).toBe(false)
    expect(s.label.split(/\s+/).filter((w) => /[^\u0600-\u06ff]/.test(w))).toHaveLength(1)
  })
})
