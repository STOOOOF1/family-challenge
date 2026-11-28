import { useCallback, useEffect, useRef, useState } from 'react'
import { Link, useNavigate } from 'react-router-dom'
import {
  Bell, CheckCircle2, Clock, LogOut, RefreshCw, Send, Shield, Sparkles,
  Star, Trophy, XCircle,
} from 'lucide-react'
import { addDays, seasonWindow } from '../lib/season'
import { readSession, rpc, todayKey, writeSession, type Session } from '../lib/supabase'
import type { Dashboard, RequestRow } from '../lib/types'
import { CardView, Confetti, Loading, Section, useToast } from '../components/ui'

const kindLabel: Record<string, string> = {
  task: 'مهمة', sleep: 'نوم', food: 'أكل', challenge: 'تحدٍ',
}

function StatusChip({ req }: { req?: RequestRow }) {
  if (!req) return null
  if (req.status === 'pending') return <span className="chip bg-amber-400/15 text-amber-200 border border-amber-400/30">معلّق</span>
  if (req.status === 'approved') return <span className="chip bg-emerald-400/15 text-emerald-200 border border-emerald-400/30">معتمد</span>
  return <span className="chip bg-red-400/15 text-red-200 border border-red-400/30" title={req.reason ?? ''}>مرفوض</span>
}

function Bar({ value, max, color }: { value: number; max: number; color: string }) {
  const pct = Math.min(100, Math.round((value / Math.max(max, 1)) * 100))
  return <div className="progress"><div style={{ width: `${pct}%`, background: color }} /></div>
}

export default function Home() {
  const toast = useToast()
  const nav = useNavigate()
  const session = readSession() as Session | null
  const [dash, setDash] = useState<Dashboard | null>(null)
  const [loading, setLoading] = useState(true)
  const [day, setDay] = useState(todayKey())
  const [tab, setTab] = useState<'tasks' | 'sleep' | 'food' | 'challenges'>('tasks')
  const [celebrate, setCelebrate] = useState(0)
  const prevLit = useRef<number | null>(null)

  const load = useCallback(async () => {
    if (!session) return
    try {
      const seasons = seasonWindow(todayKey()).map((s) => ({
        key: s.key, start: s.start, end: s.end, label: s.label,
      }))
      const args = { p_token: session.token, p_seasons: seasons }
      const data = await rpc<Dashboard>('get_dashboard', args)
      setDash(data)
      if (data.just_unlocked.length) {
        toast(`وسام جديد: ${data.just_unlocked.map((b) => b.name).join('، ')}`)
        setCelebrate((n) => n + 1)
      }
      if (prevLit.current !== null && data.lit_count > prevLit.current) {
        toast('بطاقة جديدة أضاءت! 🎉')
        setCelebrate((n) => n + 1)
      }
      prevLit.current = data.lit_count
    } catch (e) {
      const msg = (e as Error).message
      toast(msg, 'error')
      if (msg.includes('جلسة') || msg.includes('تسجيل الدخول')) {
        writeSession(null)
        nav('/login', { replace: true })
      }
    } finally {
      setLoading(false)
    }
  }, [session, toast, nav])

  useEffect(() => { load() }, [load])

  const submit = async (kind: string, refId: string) => {
    try {
      await rpc('submit_request', { p_token: session?.token, p_kind: kind, p_ref_id: refId, p_day: day })
      toast('أُرسل الطلب بانتظار اعتماد الإدارة')
      load()
    } catch (e) { toast((e as Error).message, 'error') }
  }

  const logout = async () => {
    try { await rpc('logout', { p_token: session?.token }) } catch { /* تجاهل */ }
    writeSession(null)
    nav('/login', { replace: true })
  }

  if (loading || !dash) return <Loading />

  const t = dash.totals
  const reqFor = (kind: string, name: string) =>
    dash.requests.find((r) => r.kind === kind && r.name === name && r.day === day)

  const dayOptions = [0, -1, -2, -3].map((n) => ({
    value: addDays(todayKey(), n),
    label: n === 0 ? 'اليوم' : n === -1 ? 'أمس' : `قبل ${-n} أيام`,
  }))

  const podium = dash.podium

  return (
    <div className="mx-auto max-w-5xl px-3 pb-16 pt-4 space-y-5">
      {celebrate > 0 && <Confetti seed={celebrate} />}

      <header className="flex items-center justify-between gap-3">
        <div className="flex items-center gap-3">
          <div className="grid h-11 w-11 place-items-center rounded-2xl bg-gradient-to-br from-sky-500 to-cyan-300 text-xl">✦</div>
          <div>
            <h1 className="text-lg font-extrabold leading-tight">مرحبًا، {dash.me.name}</h1>
            <p className="text-[11px] text-slate-400">موسم {t.season_label} · {t.season_start} إلى {t.season_end}</p>
          </div>
        </div>
        <div className="flex items-center gap-2">
          {dash.me.is_admin && (
            <Link to="/admin" className="btn btn-ghost relative text-xs px-3">
              <Shield size={16} /> الإدارة
              {dash.pending_count > 0 && <span className="absolute -top-2 -right-2 grid h-5 min-w-5 place-items-center rounded-full bg-red-500 px-1 text-[10px] font-bold text-white">{dash.pending_count}</span>}
            </Link>
          )}
          <button className="btn btn-ghost p-2" onClick={load} title="تحديث"><RefreshCw size={17} /></button>
          <button className="btn btn-ghost p-2" onClick={logout} title="خروج"><LogOut size={17} /></button>
        </div>
      </header>

      <Section title="منصة التتويج" action={<Trophy size={18} className="text-amber-300" />}>
        <div className="space-y-2">
          {podium.map((p, i) => (
            <div key={p.member_id} className={`flex items-center gap-3 rounded-xl px-3 py-2.5 ${
              i < 3 ? 'bg-gradient-to-l from-amber-400/15 to-transparent border border-amber-300/20' : 'bg-white/[.04]'}`}>
              <span className={`grid h-8 w-8 shrink-0 place-items-center rounded-lg text-sm font-extrabold ${
                p.rank === 1 ? 'bg-amber-300 text-amber-950' : p.rank === 2 ? 'bg-slate-300 text-slate-800'
                  : p.rank === 3 ? 'bg-amber-700 text-white' : 'bg-slate-700 text-slate-200'}`}>{p.rank}</span>
              <span className={`flex-1 font-bold text-sm ${p.member_id === dash.me.id ? 'text-sky-300' : ''}`}>
                {p.name} {p.member_id === dash.me.id && <span className="text-[10px] opacity-70">(أنت)</span>}
              </span>
              <span className="text-sm font-extrabold tabular-nums">{p.points.toLocaleString('ar-SA')}</span>
            </div>
          ))}
        </div>
      </Section>

      <Section title="بطاقتي الشخصية" action={<Sparkles size={18} className="text-cyan-300" />}>
        <div className="grid grid-cols-3 gap-2 text-center">
          {[
            { label: 'اليوم', value: t.today, goal: t.daily_goal, color: '#22d3ee' },
            { label: 'الأسبوع', value: t.week, goal: t.weekly_goal, color: '#a78bfa' },
            { label: 'الموسم', value: t.season, goal: t.weekly_goal * 5, color: '#fbbf24' },
          ].map((x) => (
            <div key={x.label} className="rounded-xl bg-white/[.04] p-3">
              <p className="text-[11px] text-slate-400">{x.label}</p>
              <p className="text-xl font-extrabold tabular-nums my-1">{x.value.toLocaleString('ar-SA')}</p>
              <Bar value={x.value} max={x.goal} color={x.color} />
            </div>
          ))}
        </div>
        <div className="mt-4 grid gap-2 text-xs text-slate-300 sm:grid-cols-2">
          <div className="rounded-xl bg-sky-400/10 border border-sky-400/20 p-3">
            بقي لك <b className="text-sky-200">{t.remaining_day}</b> نقطة لهدف اليوم ({t.daily_goal})
          </div>
          <div className="rounded-xl bg-violet-400/10 border border-violet-400/20 p-3">
            بقي لك <b className="text-violet-200">{t.remaining_week}</b> نقطة لهدف الأسبوع ({t.weekly_goal})
          </div>
        </div>
        <p className="mt-3 text-[11px] text-slate-500">
          الأسبوع من {t.week_start} إلى {t.week_end} — {
            t.week_final ? 'حُسم نهائيًا بعد انتهاء مهلة التسجيل' : 'النتيجة مؤقتة حتى انتهاء مهلة 3 أيام'
          }
        </p>
      </Section>

      <Section title="البطاقات الأربع" action={<span className="text-xs text-slate-400">{dash.lit_count} / 4 مضيئة</span>}>
        <div className="grid gap-3 sm:grid-cols-2">
          {dash.cards.map((c) => <CardView key={c.position} card={c} lit={c.position <= dash.lit_count} />)}
        </div>
      </Section>

      <Section title="الأوسمة" action={<Star size={18} className="text-amber-300" />}>
        <div className="grid gap-2 sm:grid-cols-2">
          {dash.badges.map((b) => {
            const pct = Math.min(100, Math.round((b.progress / b.target) * 100))
            return (
              <div key={b.id} className={`rounded-xl p-3 border ${b.unlocked
                ? 'bg-gradient-to-l from-amber-300/15 to-transparent border-amber-300/30'
                : 'bg-white/[.03] border-white/10 opacity-70'}`}>
                <div className="flex items-center gap-2">
                  <span className={`text-2xl ${b.unlocked ? 'drop-shadow-[0_0_8px_rgba(251,191,36,.8)]' : 'grayscale'}`}>{b.symbol}</span>
                  <div className="flex-1">
                    <p className="text-sm font-bold">{b.name}</p>
                    <p className="text-[10px] text-slate-400">
                      {b.progress.toLocaleString('ar-SA')} / {b.target.toLocaleString('ar-SA')}
                    </p>
                  </div>
                  {b.unlocked && <CheckCircle2 size={17} className="text-emerald-300" />}
                </div>
                {!b.unlocked && <div className="mt-2"><Bar value={b.progress} max={b.target} color="#fbbf24" /></div>}
              </div>
            )
          })}
        </div>
      </Section>

      <Section title="تسجيل الإنجاز" action={<Send size={17} className="text-sky-300" />}>
        <div className="flex flex-wrap items-center gap-2 mb-4">
          {dayOptions.map((o) => (
            <button key={o.value} onClick={() => setDay(o.value)}
              className={`chip border ${day === o.value ? 'bg-sky-400/20 border-sky-400/50 text-sky-100' : 'bg-white/5 border-white/10 text-slate-400'}`}>
              {o.label}
            </button>
          ))}
          <span className="mr-auto text-[10px] text-slate-500">{day}</span>
        </div>

        <div className="flex gap-1 rounded-xl bg-white/5 p-1 mb-4 overflow-x-auto">
          {([
            ['tasks', 'المهام'], ['sleep', 'النوم'], ['food', 'الأكل'], ['challenges', 'التحديات'],
          ] as const).map(([k, label]) => (
            <button key={k} onClick={() => setTab(k)}
              className={`flex-1 whitespace-nowrap rounded-lg px-3 py-2 text-xs font-bold ${tab === k ? 'bg-sky-500 text-white' : 'text-slate-400'}`}>
              {label}
            </button>
          ))}
        </div>

        {tab === 'tasks' && (
          <div className="space-y-4">
            {dash.categories.map((cat) => (
              <div key={cat.id}>
                <h4 className="text-xs font-extrabold text-slate-300 mb-2">{cat.name}</h4>
                <div className="grid gap-2 sm:grid-cols-2">
                  {cat.tasks.map((task) => {
                    const req = reqFor('task', task.name)
                    return <div key={task.id} className="flex items-center gap-2 rounded-xl bg-white/[.04] p-2.5">
                      <span className="flex-1 text-xs font-bold">{task.name}</span>
                      {req ? <StatusChip req={req} /> : (
                        <button className="btn btn-primary text-[11px] px-3 py-1.5" onClick={() => submit('task', task.id)}>
                          +{task.points}
                        </button>
                      )}
                    </div>
                  })}
                </div>
              </div>
            ))}
          </div>
        )}

        {(tab === 'sleep' || tab === 'food') && (
          <div className="grid gap-2 sm:grid-cols-3">
            {(tab === 'sleep' ? dash.sleep_levels : dash.food_levels).map((lv) => {
              const req = reqFor(tab, lv.name)
              return <div key={lv.id} className="rounded-xl bg-white/[.04] p-3">
                <div className="flex items-center justify-between gap-2">
                  <span className="text-sm font-bold">{lv.name}</span>
                  {req ? <StatusChip req={req} /> : (
                    <button className="btn btn-primary text-[11px] px-3 py-1" onClick={() => submit(tab, lv.id)}>+{lv.points}</button>
                  )}
                </div>
                {lv.cutoff && <p className="text-[10px] text-slate-500 mt-1">قبل {lv.cutoff}</p>}
              </div>
            })}
          </div>
        )}

        {tab === 'challenges' && (
          <div className="grid gap-2 sm:grid-cols-2">
            {dash.challenges.length === 0 && <p className="text-xs text-slate-500">لا توجد تحديات مفعّلة لهذا اليوم.</p>}
            {dash.challenges.map((ch) => {
              const req = reqFor('challenge', ch.title)
              return <div key={ch.id} className="rounded-xl bg-white/[.04] p-3">
                <div className="flex items-start justify-between gap-2">
                  <div><p className="text-sm font-bold">{ch.title}</p><p className="text-[11px] text-slate-400 mt-1">{ch.description}</p></div>
                  {req ? <StatusChip req={req} /> : (
                    <button className="btn btn-primary text-[11px] px-3 py-1 shrink-0" onClick={() => submit('challenge', ch.id)}>+{ch.points}</button>
                  )}
                </div>
              </div>
            })}
          </div>
        )}
      </Section>

      <Section title="سجل النقاط" action={<Clock size={17} className="text-slate-400" />}>
        <div className="space-y-2">
          {dash.point_log.length === 0 && <p className="text-xs text-slate-500">لا توجد حركات نقاط بعد.</p>}
          {dash.point_log.map((l) => (
            <div key={l.id} className="flex items-start gap-3 rounded-xl bg-white/[.03] p-2.5 text-xs">
              <span className={`font-extrabold tabular-nums ${l.delta > 0 ? 'text-emerald-300' : l.delta < 0 ? 'text-red-300' : 'text-slate-500'}`}>
                {l.delta > 0 ? '+' : ''}{l.delta}
              </span>
              <span className="flex-1 text-slate-300">{l.reason}</span>
              <span className="text-[10px] text-slate-500 whitespace-nowrap">{l.day}</span>
            </div>
          ))}
        </div>
        {dash.requests.some((r) => r.status === 'rejected') && (
          <div className="mt-4 border-t border-white/10 pt-3">
            <p className="text-xs font-bold text-red-300 mb-2 flex items-center gap-1"><XCircle size={14} /> طلبات مرفوضة</p>
            {dash.requests.filter((r) => r.status === 'rejected').slice(0, 8).map((r) => (
              <p key={r.id} className="text-[11px] text-slate-400">• {r.day} — {kindLabel[r.kind]}: {r.name} — {r.reason}</p>
            ))}
          </div>
        )}
      </Section>
    </div>
  )
}
