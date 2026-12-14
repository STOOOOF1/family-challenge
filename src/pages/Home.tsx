import { useCallback, useEffect, useRef, useState } from 'react'
import { Link, useNavigate } from 'react-router-dom'
import {
  CheckCircle2, Clock, LogOut, RefreshCw, Send, Shield, Sparkles,
  Star, Trophy, XCircle,
} from 'lucide-react'
import { addDays, seasonWindow } from '../lib/season'
import { readSession, rpc, todayKey, writeSession, type Session } from '../lib/supabase'
import type { Dashboard, RequestRow } from '../lib/types'
import { BadgeIcon, CardView, Confetti, Loading, Section, ThemeToggle, useToast } from '../components/ui'

const num = (n: number) => n.toLocaleString('en-US')
const rankWord = (rank: number) =>
  rank === 1 ? 'الأول' : rank === 2 ? 'الثاني' : rank === 3 ? 'الثالث' : `المركز ${rank}`

const kindLabel: Record<string, string> = {
  task: 'مهمة', sleep: 'نوم', food: 'أكل', challenge: 'تحدٍ',
}
const eventTypeLabel: Record<string, string> = {
  vote: 'تصويت لعضو', info: 'معلومة للعائلة',
}

function StatusChip({ req }: { req?: RequestRow }) {
  if (!req) return null
  if (req.status === 'pending') return <span className="chip bg-tint-amber text-accent-amber border border-tint-amber">معلّق</span>
  if (req.status === 'approved') return <span className="chip bg-tint-emerald text-accent-emerald border border-tint-emerald">معتمد</span>
  return <span className="chip bg-tint-red text-accent-red border border-tint-red" title={req.reason ?? ''}>مرفوض</span>
}

function RequestAction({ kind, name, refId, points, negative, requests, day, onSubmit }: {
  kind: string; name: string; refId: string; points: number; negative?: boolean
  requests: RequestRow[]; day: string; onSubmit: () => void
}) {
  const mine = requests.filter((r) => r.kind === kind && r.name === name && r.day === day)
  const open = mine.find((r) => r.status !== 'approved')
  const approved = mine.some((r) => r.status === 'approved')
  return (
    <div className="flex shrink-0 items-center gap-1.5">
      {approved && (
        <span className="chip bg-tint-emerald text-accent-emerald border border-tint-emerald"
          title="تم اعتماد هذا الطلب سابقًا، يمكنك تسجيله مرة أخرى">✓ معتمد</span>
      )}
      {open ? <StatusChip req={open} /> : (
        <button
          className={`btn ${negative ? 'btn-danger' : 'btn-primary'} text-[11px] px-3 py-1.5`}
          onClick={onSubmit}
        >
          {negative ? '' : '+'}{num(points)}
        </button>
      )}
    </div>
  )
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
  const [tab, setTab] = useState<'tasks' | 'negative' | 'sleep' | 'food' | 'challenges'>('tasks')
  const [celebrate, setCelebrate] = useState(0)
  const prevLit = useRef<number | null>(null)

  const load = useCallback(async () => {
    if (!session) return
    try {
      const args = { p_token: session.token, p_seasons: [], p_day: day }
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
  }, [session, toast, nav, day])

  useEffect(() => { load() }, [load])

  const submit = async (kind: string, refId: string) => {
    try {
      await rpc('submit_request', { p_token: session?.token, p_kind: kind, p_ref_id: refId, p_day: day })
      toast('أُرسل الطلب بانتظار اعتماد الإدارة')
      load()
    } catch (e) { toast((e as Error).message, 'error') }
  }

  const voteEvent = async (eventId: string, nomineeId: string) => {
    try {
      await rpc('vote_season_event', { p_token: session?.token, p_event_id: eventId, p_nominee_id: nomineeId })
      toast('تم تسجيل صوتك')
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

  const dayOptions = [0, -1, -2, -3].map((n) => ({
    value: addDays(todayKey(), n),
    label: n === 0 ? 'اليوم' : n === -1 ? 'أمس' : `قبل ${-n} أيام`,
  }))

  const podium = dash.podium

  return (
    <div className="mx-auto max-w-5xl px-3 pb-16 pt-4 space-y-5">
      {celebrate > 0 && <Confetti seed={celebrate} />}

      <header className="flex items-center justify-between gap-2">
        <div className="flex min-w-0 flex-1 items-center gap-2">
          <div className="grid h-10 w-10 shrink-0 place-items-center rounded-2xl bg-gradient-to-br from-sky-500 to-cyan-300 text-lg sm:h-11 sm:w-11 sm:text-xl">✦</div>
          <div className="min-w-0">
            <h1 className="truncate text-base font-extrabold leading-tight sm:text-lg">مرحبًا، {dash.me.name}</h1>
            <p className="truncate text-[11px] text-muted">موسم {t.season_label}</p>
          </div>
        </div>
        <div className="flex shrink-0 items-center gap-1 sm:gap-2">
          <ThemeToggle compact />
          {dash.me.is_admin && (
            <Link to="/admin" className="btn btn-ghost relative h-9 whitespace-nowrap px-2 text-xs sm:px-3" title="الإدارة">
              <Shield size={16} /><span className="hidden sm:inline">الإدارة</span>
              {dash.pending_count > 0 && <span className="absolute -top-2 -right-2 grid h-5 min-w-5 place-items-center rounded-full bg-red-500 px-1 text-[10px] font-bold text-oncolor">{dash.pending_count}</span>}
            </Link>
          )}
          <button className="btn btn-ghost h-9 w-9 !p-0" onClick={load} title="تحديث"><RefreshCw size={17} /></button>
          <button className="btn btn-ghost h-9 w-9 !p-0" onClick={logout} title="خروج"><LogOut size={17} /></button>
        </div>
      </header>

      <Section title="منصة التتويج" action={<Trophy size={18} className="text-accent-amber" />}>
        {podium.length === 0 ? (
          <p className="text-xs text-faint">لا يوجد أعضاء في الموسم بعد.</p>
        ) : (
          <>
            {/* نأخذ أول ثلاثة أشخاص حسب الترتيب لا حسب رقم المركز، حتى لا يختفي أحد عند التعادل */}
            <div dir="rtl" className="flex items-end justify-center gap-2">
              {[podium[1], podium[0], podium[2]].map((p, idx) => p ? (
                <div key={p.member_id} className={`flex w-24 flex-col items-center justify-end rounded-t-2xl border border-tint-amber px-2 pb-3 pt-2 text-center sm:w-32 ${
                  idx === 1 ? 'h-36 bg-gradient-to-t from-tint-amber to-panel' : 'h-24 bg-panel'}`}>
                  <span className={`grid h-7 w-7 place-items-center rounded-full text-xs font-extrabold ${
                    idx === 1 ? 'bg-amber-300 text-amber-950' : idx === 0 ? 'bg-slate-300 text-slate-800' : 'rank-3'}`}>
                    {p.rank}
                  </span>
                  <span className="mt-1 w-full truncate text-xs font-bold" title={p.name}>{p.name}</span>
                  <span className="text-[11px] font-extrabold tabular-nums text-accent-amber">{num(p.points)}</span>
                  <span className="mt-auto text-[9px] text-faint">{rankWord(p.rank)}</span>
                </div>
              ) : <div key={`empty-${idx}`} className="h-24 w-24 sm:w-32" />)}
            </div>
            {podium.length > 3 && (
              <div className="mt-4 grid gap-2 border-t border-line pt-3 sm:grid-cols-2">
                {podium.slice(3).map((p) => (
                  <div key={p.member_id} className="flex items-center gap-3 rounded-xl bg-panel px-3 py-2">
                    <span className="grid h-8 w-8 shrink-0 place-items-center rounded-lg border border-line bg-panel text-sm font-extrabold text-muted">
                      {p.rank}
                    </span>
                    <span className={`flex-1 truncate text-sm font-bold ${p.member_id === dash.me.id ? 'text-accent-sky' : ''}`}>
                      {p.name} {p.member_id === dash.me.id && <span className="text-[10px] opacity-70">(أنت)</span>}
                    </span>
                    <span className="text-sm font-extrabold tabular-nums">{num(p.points)}</span>
                  </div>
                ))}
              </div>
            )}
          </>
        )}
      </Section>

      <Section title="بطاقتي الشخصية" action={<Sparkles size={18} className="text-accent-sky" />}>
        <div className="grid grid-cols-3 gap-2 text-center">
          {[
            { label: 'اليوم', value: t.today, goal: t.daily_goal, color: '#22d3ee' },
            { label: 'الأسبوع', value: t.week, goal: t.weekly_goal, color: '#a78bfa' },
            { label: 'الموسم', value: t.season, goal: t.weekly_goal * 5, color: '#fbbf24' },
          ].map((x) => (
            <div key={x.label} className="rounded-xl bg-panel p-3">
              <p className="text-[11px] text-muted">{x.label}</p>
              <p className="text-xl font-extrabold tabular-nums my-1">{x.value.toLocaleString('en-US')}</p>
              <Bar value={x.value} max={x.goal} color={x.color} />
            </div>
          ))}
        </div>
        <div className="mt-4 grid gap-2 text-xs text-muted sm:grid-cols-2">
          <div className="rounded-xl bg-tint-sky border border-tint-sky p-3">
            بقي لك <b className="text-accent-sky">{t.remaining_day}</b> نقطة لهدف اليوم ({t.daily_goal})
          </div>
          <div className="rounded-xl bg-tint-violet border border-tint-violet p-3">
            بقي لك <b className="text-accent-violet">{t.remaining_week}</b> نقطة لهدف الأسبوع ({t.weekly_goal})
          </div>
        </div>
        <p className="mt-3 text-[11px] text-faint">
          الأسبوع من {t.week_start} إلى {t.week_end} — {
            t.week_final ? 'انتهى هذا الأسبوع — تظهر البطاقات المضيئة الآن' : 'ما زال الأسبوع جاريًا'
          }
        </p>
      </Section>

      <Section title="البطاقات الأربع" action={<span className="text-xs text-muted">{dash.lit_count} / 4 مضيئة</span>}>
        {(() => {
          const cards = dash.cards?.length ? dash.cards : [
            { position: 1, name: 'البرونزية', reward: 'مكافأة بسيطة يحددها الأدمن' },
            { position: 2, name: 'الفضية', reward: 'مكافأة أفضل من الأولى' },
            { position: 3, name: 'الذهبية', reward: 'مكافأة قوية ومميزة' },
            { position: 4, name: 'الماسة', reward: 'مكافأة كبيرة ومميزة جدًا' },
          ]
          return (
            <div className="grid grid-cols-2 gap-2 sm:grid-cols-4">
              {cards.map((c) => <CardView key={c.position} card={c} lit={c.position <= dash.lit_count} />)}
            </div>
          )
        })()}
      </Section>

      <Section title="فعاليات الموسم" action={<Sparkles size={18} className="text-accent-violet" />}>
        {(dash.season_events?.length ?? 0) === 0 ? (
          <p className="text-xs text-faint">لا توجد فعاليات حالياً. تضاف من لوحة الإدارة.</p>
        ) : (
          <div className="space-y-4">
            {dash.season_events.map((ev) => {
              const type = ev.event_type ?? 'vote'
              return (
                <div key={ev.id} className="rounded-2xl border border-tint-violet bg-panel p-4">
                  <div className="flex flex-wrap items-center gap-2">
                    <h3 className="text-base font-extrabold text-accent-sky">{ev.title}</h3>
                    <span className="chip bg-tint-violet text-accent-violet">{eventTypeLabel[type] ?? 'تصويت لعضو'}</span>
                  </div>
                  {ev.description && <p className="mt-1 text-xs leading-relaxed text-muted">{ev.description}</p>}
                  {type === 'vote' && (
                    <>
                      <p className="mt-3 mb-2 text-[11px] font-bold text-faint">تصويت الأعضاء — اختر عضوًا واحدًا</p>
                      <div className="grid gap-2 sm:grid-cols-2">
                        {(ev.votes ?? []).map((v) => {
                          const mine = ev.my_vote === v.member_id
                          return (
                            <button
                              key={v.member_id}
                              onClick={() => voteEvent(ev.id, v.member_id)}
                              className={`flex items-center gap-2 rounded-xl border px-3 py-2 text-right transition ${
                                mine ? 'border-tint-sky bg-tint-sky' : 'border-line bg-panel hover:border-tint-sky'
                              }`}
                            >
                              <span className={`flex-1 text-xs font-bold ${mine ? 'text-accent-sky' : ''}`}>{v.name}</span>
                              <span className="text-[10px] text-faint">{num(v.votes)} صوت</span>
                              {mine && <CheckCircle2 size={15} className="text-accent-emerald" />}
                            </button>
                          )
                        })}
                      </div>
                    </>
                  )}
                </div>
              )
            })}
          </div>
        )}
      </Section>

      <Section title="الأوسمة" action={<Star size={18} className="text-accent-amber" />}>
        <div className="grid gap-2 sm:grid-cols-2">
          {dash.badges.map((b) => (
            <div key={b.id} className={`rounded-xl p-3 border ${b.unlocked
              ? 'bg-gradient-to-l from-tint-amber to-transparent border-tint-amber'
              : 'bg-panel border-line opacity-75'}`}>
              <div className="flex items-center gap-2">
                <span className={b.unlocked ? '' : 'grayscale opacity-70'}><BadgeIcon icon={b.icon} /></span>
                <div className="min-w-0 flex-1">
                  <p className="text-sm font-bold">{b.name}</p>
                  <p className="text-[10px] text-muted">الشرط: {b.condition_text || `${num(b.target)} نقطة`}</p>
                  <p className="text-[10px] text-faint">
                    {num(b.progress)} / {num(b.target)}
                    {b.reward && <span className="text-accent-amber"> · الجائزة: {b.reward}</span>}
                  </p>
                </div>
                {b.unlocked && <CheckCircle2 size={17} className="text-accent-emerald" />}
              </div>
              {!b.unlocked && <div className="mt-2"><Bar value={b.progress} max={b.target} color="#fbbf24" /></div>}
            </div>
          ))}
        </div>
      </Section>

      <Section title="تسجيل الإنجاز" action={<Send size={17} className="text-accent-sky" />}>
        <div className="flex flex-wrap items-center gap-2 mb-4">
          {dayOptions.map((o) => (
            <button key={o.value} onClick={() => setDay(o.value)}
              className={`chip border ${day === o.value ? 'bg-tint-sky border-tint-sky text-accent-sky' : 'bg-panel border-line text-muted'}`}>
              {o.label}
            </button>
          ))}
          <span className="mr-auto text-[10px] text-faint">{day}</span>
        </div>

        <div className="flex gap-1 rounded-xl bg-panel p-1 mb-4 overflow-x-auto">
          {([
            ['tasks', 'المهام'], ['negative', 'أعمال سلبية'], ['sleep', 'النوم'],
            ['food', 'الأكل'], ['challenges', 'التحديات'],
          ] as const).map(([k, label]) => (
            <button key={k} onClick={() => setTab(k)}
              className={`flex-1 whitespace-nowrap rounded-lg px-3 py-2 text-xs font-bold ${tab === k ? 'active-tab' : 'text-muted'}`}>
              {label}
            </button>
          ))}
        </div>

        {(tab === 'tasks' || tab === 'negative') && (
          <div className="space-y-4">
            {tab === 'negative' && (
              <p className="rounded-xl bg-tint-red border border-tint-red p-3 text-xs text-accent-red">
                هذه الأعمال تخصم نقاطًا من صاحبها بعد اعتماد الإدارة. اختر اليوم ثم سجّل ما حدث.
              </p>
            )}
            {dash.categories
              .filter((cat) => tab === 'negative'
                ? cat.name === 'أعمال سلبية'
                : cat.name !== 'أعمال سلبية')
              .map((cat) => (
                <div key={cat.id}>
                  <h4 className="text-xs font-extrabold text-muted mb-2">{cat.name}</h4>
                  <div className="grid gap-2 sm:grid-cols-2">
                    {cat.tasks.map((task) => {
                      const negative = task.points < 0
                      return <div key={task.id} className={`flex items-center gap-2 rounded-xl bg-panel p-2.5 ${negative ? 'border border-tint-red' : ''}`}>
                        <span className={`flex-1 text-xs font-bold ${negative ? 'text-accent-red' : ''}`}>{task.name}</span>
                        <RequestAction kind="task" name={task.name} refId={task.id} points={task.points}
                          negative={negative} requests={dash.requests} day={day}
                          onSubmit={() => submit('task', task.id)} />
                      </div>
                    })}
                  </div>
                </div>
              ))}
          </div>
        )}

        {(tab === 'sleep' || tab === 'food') && (
          <div className="grid gap-2 sm:grid-cols-3">
            {(tab === 'sleep' ? dash.sleep_levels : dash.food_levels).map((lv) => (
              <div key={lv.id} className="rounded-xl bg-panel p-3">
                <div className="flex items-center justify-between gap-2">
                  <span className="text-sm font-bold">{lv.name}</span>
                  <RequestAction kind={tab} name={lv.name} refId={lv.id} points={lv.points}
                    requests={dash.requests} day={day} onSubmit={() => submit(tab, lv.id)} />
                </div>
                {lv.cutoff && <p className="text-[10px] text-faint mt-1">قبل {lv.cutoff}</p>}
              </div>
            ))}
          </div>
        )}

        {tab === 'challenges' && (
          <div className="grid gap-2 sm:grid-cols-2">
            {dash.challenges.length === 0 && <p className="text-xs text-faint">لا توجد تحديات مفعّلة لهذا اليوم.</p>}
            {dash.challenges.map((ch) => (
              <div key={ch.id} className="rounded-xl bg-panel p-3">
                <div className="flex items-start justify-between gap-2">
                  <div><p className="text-sm font-bold">{ch.title}</p><p className="text-[11px] text-muted mt-1">{ch.description}</p></div>
                  <RequestAction kind="challenge" name={ch.title} refId={ch.id} points={ch.points}
                    requests={dash.requests} day={day} onSubmit={() => submit('challenge', ch.id)} />
                </div>
              </div>
            ))}
          </div>
        )}
      </Section>

      <Section title="سجل النقاط" action={<Clock size={17} className="text-muted" />}>
        <div className="space-y-2">
          {dash.point_log.length === 0 && <p className="text-xs text-faint">لا توجد حركات نقاط بعد.</p>}
          {dash.point_log.map((l) => (
            <div key={l.id} className="flex items-start gap-3 rounded-xl bg-panel p-2.5 text-xs">
              <span className={`font-extrabold tabular-nums ${l.delta > 0 ? 'text-accent-emerald' : l.delta < 0 ? 'text-accent-red' : 'text-faint'}`}>
                {l.delta > 0 ? '+' : ''}{num(l.delta)}
              </span>
              <span className="flex-1 text-muted">{l.reason}</span>
              <span className="text-[10px] text-faint whitespace-nowrap">{l.day}</span>
            </div>
          ))}
        </div>
        {dash.requests.some((r) => r.status === 'rejected') && (
          <div className="mt-4 border-t border-line pt-3">
            <p className="text-xs font-bold text-accent-red mb-2 flex items-center gap-1"><XCircle size={14} /> طلبات مرفوضة</p>
            {dash.requests.filter((r) => r.status === 'rejected').slice(0, 8).map((r) => (
              <p key={r.id} className="text-[11px] text-muted">• {r.day} — {kindLabel[r.kind]}: {r.name} — {r.reason}</p>
            ))}
          </div>
        )}
      </Section>
    </div>
  )
}


