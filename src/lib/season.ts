/**
 * حكم الموسم الهجري واحد: كل أسبوع (أحد → سبت) يُنسب إلى الشهر الهجري الذي
 * تقع فيه 4 أيام أو أكثر من أيامه. فيكون للموسم 4 أو 5 أسابيع كاملة،
 * ويبدأ الموسم وينتهي على حدود أسبوع.
 *
 * كل التواريخ هنا «تاريخ مدني بتوقيت الرياض» بصيغة YYYY-MM-DD، لا تُستخدم
 * toISOString() لاستخراج اليوم.
 */

export type DateKey = string

export type SeasonBoundary = {
  key: string
  label: string
  start: DateKey
  end: DateKey
  weeks: DateKey[]
}

export type MonthKeyFn = (dateKey: DateKey) => string

const pad = (n: number) => String(n).padStart(2, '0')

/** تحويل رقم عربي إلى لاتيني */
const toLatinDigits = (s: string) =>
  s.replace(/[\u0660-\u0669]/g, (d) => String(d.charCodeAt(0) - 0x0660))
    .replace(/[\u06f0-\u06f9]/g, (d) => String(d.charCodeAt(0) - 0x06f0))

export function formatDateKey(date: Date): DateKey {
  return `${date.getUTCFullYear()}-${pad(date.getUTCMonth() + 1)}-${pad(date.getUTCDate())}`
}

export function parseDateKey(key: DateKey): Date {
  return new Date(`${key}T12:00:00Z`)
}

export function addDays(key: DateKey, days: number): DateKey {
  const d = parseDateKey(key)
  d.setUTCDate(d.getUTCDate() + days)
  return formatDateKey(d)
}

/** integer 0 = الأحد ... 6 = السبت */
export function weekday(key: DateKey): number {
  return parseDateKey(key).getUTCDay()
}

/** جمعة السبت السابق (أو اليوم إن كان الأحد) */
export function weekStart(key: DateKey): DateKey {
  return addDays(key, -weekday(key))
}

/** السبت التالي */
export function weekEnd(start: DateKey): DateKey {
  return addDays(start, 6)
}

/** مفتاح الشهر الهجري بتقويم أم القرى لتاريخ مدني بتوقيت الرياض */
export const ummalquraMonthKey: MonthKeyFn = (key) => {
  const parts = new Intl.DateTimeFormat('en-u-ca-islamic-umalqura-nu-latn', {
    timeZone: 'Asia/Riyadh',
    year: 'numeric',
    month: 'numeric',
  }).formatToParts(parseDateKey(key))
  const year = toLatinDigits(parts.find((p) => p.type === 'year')?.value ?? '')
  const month = toLatinDigits(parts.find((p) => p.type === 'month')?.value ?? '')
  return `${year}-${month}`
}

/**
 * اسم واحد فقط للشهر الهجري مع سنته، بالأرقام اللاتينية: «جمادى الأولى 1448».
 * لا يُعاد اسم الشهر أو رقمه داخل النص.
 */
export function hijriLabel(reference: DateKey): string {
  const parts = new Intl.DateTimeFormat('ar-u-ca-islamic-umalqura-nu-latn', {
    timeZone: 'Asia/Riyadh',
    year: 'numeric',
    month: 'long',
  }).formatToParts(parseDateKey(reference))
  const month = toLatinDigits(parts.find((p) => p.type === 'month')?.value ?? '').trim()
  const year = toLatinDigits(parts.find((p) => p.type === 'year')?.value ?? '').trim()
  return `${month} ${year}`
}

/**
 * الدالة الوحيدة التي تحسب حدود الموسم. يمكن حقن دالة التقويم في الاختبارات.
 */
export function resolveSeasonBoundaries(
  reference: DateKey,
  monthKey: MonthKeyFn = ummalquraMonthKey,
): SeasonBoundary {
  const key = monthKey(reference)

  // أول وآخر يوم في الشهر الهجري الذي يقع فيه التاريخ المطلوب
  let first = reference
  while (monthKey(addDays(first, -1)) === key) first = addDays(first, -1)
  let last = reference
  while (monthKey(addDays(last, 1)) === key) last = addDays(last, 1)

  // كم يومًا من هذا الشهر في كل أسبوع (أحد → سبت)؟
  const counts = new Map<DateKey, number>()
  for (let d = first; d <= last; d = addDays(d, 1)) {
    const ws = weekStart(d)
    counts.set(ws, (counts.get(ws) ?? 0) + 1)
  }

  // الأسابيع التي لها 4 أيام أو أكثر 결정 حدود الموسم. نأخذ أول وآخر أسبوع
  // لضمان أن الموسم متصل ولا يتوسطه أسبوع أقلية.
  const qualifying = [...counts.entries()]
    .filter(([, count]) => count >= 4)
    .map(([ws]) => ws)
    .sort()

  const weeks = qualifying.length
    ? qualifying
    : [...counts.keys()].sort()

  const start = weeks[0]
  const end = weekEnd(weeks[weeks.length - 1])
  const weekList: DateKey[] = []
  for (let w = start; w <= end; w = addDays(w, 7)) weekList.push(w)

  return { key, label: hijriLabel(reference), start, end, weeks: weekList }
}

/** أسابيع الموسم مع حالتها: نهائية أم مؤقتة (بعد 3 أيام مهلة) */
export function weekStatus(weekStartKey: DateKey, today: DateKey) {
  return addDays(weekEnd(weekStartKey), 3) < today ? 'final' : 'tentative'
}

/** كل المواسم المطلوبة للعرض: السابق، الحالي، والتالي (لمزامنة الخادم) */
export function seasonWindow(today: DateKey): SeasonBoundary[] {
  const current = resolveSeasonBoundaries(today)
  const previous = resolveSeasonBoundaries(addDays(current.start, -1))
  const next = resolveSeasonBoundaries(addDays(current.end, 1))
  return [previous, current, next]
}
