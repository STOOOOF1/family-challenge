import { useCallback, useEffect, useState } from 'react'
import { Link } from 'react-router-dom'
import { ArrowRight, Check, CheckCheck, Trash2, UserPlus, X } from 'lucide-react'
import { todayKey } from '../lib/supabase'
import { rpc } from '../lib/supabase'
import { weekStart } from '../lib/season'
import type {
  AdminBadge, AdminCategory, AdminChallenge, AdminData, AdminTask, Level, PendingRow, SeasonRow,
} from '../lib/types'
import {
  BADGE_ICONS, BadgeIcon, Loading, Modal, ThemeToggle, badgeIconLabel, useToast,
} from '../components/ui'

const num = (n: number) => n.toLocaleString('en-US')

type TaskForm = {
  p_id: string | null
  p_category_id: string
  p_name: string
  p_points: number
  p_sort: number
  p_active: boolean
  p_mode: 'always' | 'day' | 'week'
  p_day: string | null
  p_week_start: string | null
}

function scheduleLabel(t: AdminTask) {
  if (t.days?.length) return `يوم ${t.days.join('، ')}`
  if (t.weeks?.length) return `أسبوع ${t.weeks.join('، ')}`
  return 'كل يوم'
}

type Tab = 'requests' | 'points' | 'content' | 'rules' | 'events' | 'members' | 'archive'

const conditionLabels: Record<string, string> = {
  category_count: 'عدد مهام من تصنيف', task_count: 'عدد مرات مهمة محددة',
  sleep_early_days: 'أيام نوم مبكر', food_healthy_days: 'أيام أكل صحي',
  challenge_count: 'عدد التحديات', total_points: 'مجموع النقاط', highest_card: 'أعلى بطاقة مضيئة',
}

const eventTypeLabel: Record<string, string> = {
  vote: 'تصويت لعضو', info: 'معلومة للعائلة',
}
const eventType = (ev: { event_type?: string }) => eventTypeLabel[ev.event_type ?? 'vote'] ?? 'تصويت لعضو'

export default function Admin() {
  const toast = useToast()
  const [data, setData] = useState<AdminData | null>(null)
  const [tab, setTab] = useState<Tab>('requests')
  const [rejectFor, setRejectFor] = useState<PendingRow | null>(null)
  const [rejectReason, setRejectReason] = useState('')
  const [manual, setManual] = useState({ member_id: '', delta: '10', reason: '', day: todayKey() })
  const [newCat, setNewCat] = useState('')
  const [editTask, setEditTask] = useState<{ categoryId: string; task?: AdminTask } | null>(null)
  const [editLevel, setEditLevel] = useState<{ kind: 'sleep' | 'food'; level?: (Level & { sort: number; active: boolean }) } | null>(null)
  const [editChallenge, setEditChallenge] = useState<AdminChallenge | 'new' | null>(null)
  const [challengeDay, setChallengeDay] = useState(todayKey())
  const [goals, setGoals] = useState({ daily: '150', weekly: '1000' })
  const [editBadge, setEditBadge] = useState<AdminBadge | 'new' | null>(null)
  const [newMember, setNewMember] = useState({ name: '', pin: '' })
  const [newSeason, setNewSeason] = useState({ label: 'الموسم الجديد', start: todayKey() })
  const [editMember, setEditMember] = useState<{ id: string; name: string } | null>(null)
  const [memberName, setMemberName] = useState('')
  const [editEvent, setEditEvent] = useState<import('../lib/types').AdminSeasonEvent | 'new' | null>(null)
  const [resetFor, setResetFor] = useState<{ id: string; name: string } | null>(null)
  const [resetPin, setResetPin] = useState('')

  const load = useCallback(async () => {
    try {
      const d = await rpc<AdminData>('get_admin_data', { p_token: sessionToken() })
      setData(d)
      setGoals({
        daily: String(d.settings?.goals?.daily_goal ?? 150),
        weekly: String(d.settings?.goals?.weekly_goal ?? 1000),
      })
      if (!manual.member_id && d.members[0]) setManual((m) => ({ ...m, member_id: d.members[0].id }))
    } catch (e) { toast((e as Error).message, 'error') }
  }, [toast, manual.member_id])

  useEffect(() => { load() }, [load])

  const run = async (fn: string, args: Record<string, unknown>, msg: string) => {
    try { await rpc(fn, args); toast(msg); await load() }
    catch (e) { toast((e as Error).message, 'error') }
  }

  if (!data) return <Loading />

  const tabs: Array<[Tab, string]> = [
    ['requests', 'الطلبات'], ['points', 'النقاط اليدوية'], ['content', 'المحتوى'],
    ['rules', 'البطاقات والأوسمة'], ['events', 'الفعاليات'],
    ['members', 'الأفراد'], ['archive', 'الأرشيف'],
  ]

  return (
    <div className="mx-auto max-w-6xl px-3 pb-16 pt-4 space-y-4">
      <header className="flex items-center justify-between gap-2">
        <div className="min-w-0 flex-1">
          <h1 className="text-lg font-extrabold sm:text-xl">لوحة الإدارة</h1>
          <p className="line-clamp-2 text-[11px] text-muted">الأم وحدها تدير المحتوى وتعتمد الطلبات، بما فيها طلباتها.</p>
        </div>
        <div className="flex shrink-0 items-center gap-1 sm:gap-2">
          <ThemeToggle compact />
          <Link to="/" className="btn btn-ghost h-9 whitespace-nowrap px-2 text-xs sm:px-3" title="صفحتي">
            <ArrowRight size={16} /><span className="hidden sm:inline">صفحتي</span>
          </Link>
        </div>
      </header>

      <div className="flex gap-1 overflow-x-auto rounded-xl bg-panel p-1">
        {tabs.map(([k, label]) => (
          <button key={k} onClick={() => setTab(k)}
            className={`whitespace-nowrap rounded-lg px-3 py-2 text-xs font-bold ${tab === k ? 'active-tab' : 'text-muted'}`}>
            {label}{k === 'requests' && data.pending.length > 0 && ` (${data.pending.length})`}
          </button>
        ))}
      </div>

      {/* الطلبات */}
      {tab === 'requests' && (
        <div className="space-y-4">
          <div className="grid gap-2 sm:grid-cols-2">
            {Array.from(new Set(data.pending.map((p) => p.member_id))).map((mid) => {
              const name = data.pending.find((p) => p.member_id === mid)?.member_name
              return <div key={mid} className="glass flex items-center justify-between rounded-xl p-3">
                <span className="text-sm font-bold">{name}</span>
                <button className="btn btn-primary text-xs px-3 py-1.5"
                  onClick={() => run('approve_all', { p_token: sessionToken(), p_member_id: mid }, `اعتماد كل طلبات ${name}`)}>
                  <CheckCheck size={15} /> اعتماد الكل
                </button>
              </div>
            })}
          </div>
          <div className="glass rounded-2xl p-4">
            {data.pending.length === 0 && <p className="text-sm text-muted">لا توجد طلبات معلّقة.</p>}
            <div className="space-y-2">
              {data.pending.map((p) => (
                <div key={p.id} className="flex flex-wrap items-center gap-2 rounded-xl bg-panel p-3 text-xs">
                  <span className="font-extrabold text-accent-sky">{p.member_name}</span>
                  <span className="text-muted">{p.name}</span>
                  <span className="text-faint">{p.day}</span>
                  <span className={`font-bold ${p.points < 0 ? 'text-accent-red' : 'text-accent-emerald'}`}>
                    {p.points > 0 ? '+' : ''}{num(p.points)}
                  </span>
                  <div className="mr-auto flex gap-2">
                    <button className="btn btn-primary text-[11px] px-3 py-1"
                      onClick={() => run('review_request', { p_token: sessionToken(), p_request_id: p.id, p_approve: true }, 'تم الاعتماد')}>
                      <Check size={14} /> اعتماد
                    </button>
                    <button className="btn btn-danger text-[11px] px-3 py-1"
                      onClick={() => { setRejectFor(p); setRejectReason('') }}>
                      <X size={14} /> رفض
                    </button>
                  </div>
                </div>
              ))}
            </div>
          </div>
          <div className="glass rounded-2xl p-4">
            <h3 className="text-sm font-extrabold mb-3">آخر الطلبات</h3>
            <div className="space-y-1.5">
              {data.requests.map((r) => (
                <p key={r.id} className="text-[11px] text-muted flex gap-2">
                  <span className="text-muted font-bold">{r.member_name}</span>
                  <span>{r.name}</span><span className="text-faint">{r.day}</span>
                  <span className={r.status === 'approved' ? 'text-accent-emerald' : r.status === 'rejected' ? 'text-accent-red' : 'text-accent-amber'}>
                    {r.status === 'approved' ? 'معتمد' : r.status === 'rejected' ? `مرفوض: ${r.reason}` : 'معلّق'}
                  </span>
                </p>
              ))}
            </div>
          </div>
          <div className="glass rounded-2xl p-4">
            <h3 className="text-sm font-extrabold mb-1">الطلبات المرفوضة</h3>
            <p className="text-[11px] text-faint mb-3">
              يمكنك اعتماد أي طلب مرفوض سابقًا؛ تُضاف نقاطه عند الاعتماد. لا يمكن رفضه مرتين.
            </p>
            {data.requests.filter((r) => r.status === 'rejected').length === 0 && (
              <p className="text-sm text-muted">لا توجد طلبات مرفوضة.</p>
            )}
            <div className="space-y-2">
              {data.requests.filter((r) => r.status === 'rejected').map((r) => (
                <div key={r.id} className="flex flex-wrap items-center gap-2 rounded-xl bg-panel p-3 text-xs">
                  <span className="font-extrabold text-accent-sky">{r.member_name}</span>
                  <span>{r.name}</span>
                  <span className="text-faint">{r.day}</span>
                  <span className="font-bold text-accent-red">{num(r.points)}</span>
                  <span className="text-faint">السبب: {r.reason}</span>
                  <button className="btn btn-primary text-[11px] px-3 py-1 mr-auto"
                    onClick={() => run('review_request', {
                      p_token: sessionToken(), p_request_id: r.id, p_approve: true,
                    }, 'تم اعتماد الطلب المرفوض')}>
                    <Check size={14} /> اعتماد
                  </button>
                </div>
              ))}
            </div>
          </div>
        </div>
      )}

      {/* النقاط اليدوية */}
      {tab === 'points' && (
        <div className="glass max-w-xl rounded-2xl p-5 space-y-4">
          <h3 className="text-base font-extrabold">إضافة أو خصم نقاط</h3>
          <div><label>العضو</label>
            <select value={manual.member_id} onChange={(e) => setManual({ ...manual, member_id: e.target.value })}>
              {data.members.map((m) => <option key={m.id} value={m.id}>{m.name}</option>)}
            </select>
          </div>
          <div className="grid grid-cols-2 gap-3">
            <div><label>النقاط (سالب للخصم)</label>
              <input type="number" value={manual.delta} onChange={(e) => setManual({ ...manual, delta: e.target.value })} /></div>
            <div><label>التاريخ</label>
              <input type="date" value={manual.day} onChange={(e) => setManual({ ...manual, day: e.target.value })} /></div>
          </div>
          <div><label>السبب (إجباري ويظهر للعضو)</label>
            <input value={manual.reason} onChange={(e) => setManual({ ...manual, reason: e.target.value })} placeholder="مثال: مساعدة إضافية في المطبخ" /></div>
          <button className="btn btn-primary w-full" onClick={() => run('manual_points', {
            p_token: sessionToken(), p_member_id: manual.member_id, p_delta: Number(manual.delta),
            p_reason: manual.reason, p_day: manual.day,
          }, 'تم تسجيل النقاط')}>حفظ</button>
        </div>
      )}

      {/* المحتوى */}
      {tab === 'content' && (
        <div className="space-y-4">
          <div className="glass rounded-2xl p-4">
            <div className="flex items-center gap-2 mb-3">
              <input value={newCat} onChange={(e) => setNewCat(e.target.value)} placeholder="تصنيف جديد" />
              <button className="btn btn-primary text-xs whitespace-nowrap" onClick={() => {
                if (!newCat.trim()) return toast('اكتب اسم التصنيف', 'error')
                run('admin_save_category', { p_token: sessionToken(), p_id: null, p_name: newCat, p_sort: 99, p_active: true }, 'أُضيف التصنيف')
                setNewCat('')
              }}>إضافة</button>
            </div>
            {data.categories.map((c: AdminCategory) => (
              <div key={c.id} className="border-t border-line py-3">
                <div className="flex items-center justify-between mb-2">
                  <h4 className={`text-sm font-extrabold ${c.active ? '' : 'opacity-50 line-through'}`}>{c.name}</h4>
                  <button className="btn btn-ghost text-[11px] px-2 py-1" onClick={() => setEditTask({ categoryId: c.id })}>+ مهمة</button>
                </div>
                <div className="grid gap-1.5 sm:grid-cols-2">
                  {c.tasks.map((t) => (
                    <div key={t.id} className="flex items-center gap-2 rounded-lg bg-panel p-2 text-xs">
                      <span className={`flex-1 ${t.active ? '' : 'line-through opacity-50'}`}>
                        {t.name} ({num(t.points)})
                        <span className="mr-2 text-[10px] text-faint">{scheduleLabel(t)}</span>
                      </span>
                      <button className="text-accent-sky" onClick={() => setEditTask({ categoryId: c.id, task: t })}>تعديل</button>
                      <button className="text-faint" title={t.active ? 'إخفاء' : 'تفعيل'}
                        onClick={() => run('admin_save_task', {
                          p_token: sessionToken(), p_id: t.id, p_category_id: c.id, p_name: t.name,
                          p_points: t.points, p_sort: t.sort, p_active: !t.active,
                        }, 'تم التعديل')}>{t.active ? 'إخفاء' : 'تفعيل'}</button>
                    </div>
                  ))}
                </div>
              </div>
            ))}
          </div>

          <div className="grid gap-4 md:grid-cols-2">
            {(['sleep', 'food'] as const).map((kind) => (
              <div key={kind} className="glass rounded-2xl p-4">
                <div className="flex items-center justify-between mb-2">
                  <h4 className="text-sm font-extrabold">{kind === 'sleep' ? 'مستويات النوم' : 'مستويات الأكل'}</h4>
                  <button className="btn btn-ghost text-[11px] px-2 py-1" onClick={() => setEditLevel({ kind })}>+ مستوى</button>
                </div>
                {(kind === 'sleep' ? data.sleep_levels : data.food_levels).map((lv) => (
                  <div key={lv.id} className="flex items-center gap-2 rounded-lg bg-panel p-2 mb-1.5 text-xs">
                    <span className={`flex-1 ${lv.active ? '' : 'opacity-50'}`}>{lv.name} — {lv.points} نقطة {lv.cutoff ? `قبل ${lv.cutoff}` : ''}</span>
                    <button className="text-accent-sky" onClick={() => setEditLevel({ kind, level: lv })}>تعديل</button>
                  </div>
                ))}
              </div>
            ))}
          </div>

          <div className="glass rounded-2xl p-4">
            <div className="flex flex-wrap items-center gap-2 mb-3">
              <h4 className="text-sm font-extrabold ml-auto">التحديات</h4>
              <input type="date" className="w-auto" value={challengeDay} onChange={(e) => setChallengeDay(e.target.value)} />
              <button className="btn btn-primary text-xs" onClick={() => setEditChallenge('new')}>+ تحدٍ</button>
            </div>
            {data.challenges.map((ch) => (
              <div key={ch.id} className="flex flex-wrap items-center gap-2 border-t border-line py-3 text-xs">
                <div className="flex-1 min-w-40">
                  <p className={`font-bold ${ch.active ? '' : 'opacity-50'}`}>{ch.title} (+{ch.points})</p>
                  <p className="text-[11px] text-faint">{ch.description}</p>
                </div>
                <button className="text-accent-sky" onClick={() => setEditChallenge(ch)}>تعديل</button>
                <button className={`chip border ${ch.days.includes(challengeDay)
                  ? 'bg-tint-emerald border-tint-emerald text-accent-emerald' : 'bg-panel border-line text-muted'}`}
                  onClick={() => run('admin_set_challenge_day', {
                    p_token: sessionToken(), p_challenge_id: ch.id, p_day: challengeDay, p_enabled: !ch.days.includes(challengeDay),
                  }, 'تم تحديث تفعيل التحدي')}>
                  {ch.days.includes(challengeDay) ? 'مفعّل هذا اليوم' : 'تفعيل هذا اليوم'}
                </button>
              </div>
            ))}
          </div>
        </div>
      )}

      {/* الفعاليات */}
      {tab === 'events' && (
        <div className="glass rounded-2xl p-4">
          <div className="mb-3 flex items-center justify-between">
            <h3 className="text-sm font-extrabold">فعاليات الموسم</h3>
            <button className="btn btn-primary text-xs" onClick={() => setEditEvent('new')}>+ فعالية</button>
          </div>
          <p className="mb-3 text-[11px] text-muted">
            الفعالية تظهر للأعضاء تحت البطاقات. اختر نوعها: تصويت لعضو، أو معلومة تقرأها العائلة بدون تصويت.
          </p>
          <div className="space-y-2">
            {(data.season_events ?? []).length === 0 && (
              <p className="text-xs text-faint">لا توجد فعاليات بعد. أضف أول فعالية بهذا الزر.</p>
            )}
            {(data.season_events ?? []).map((ev) => (
              <div key={ev.id} className="flex flex-wrap items-center gap-2 rounded-lg bg-panel p-3 text-xs">
                <div className="min-w-0 flex-1">
                  <p className={`font-bold ${ev.active ? '' : 'opacity-50'}`}>{ev.title}</p>
                  {ev.description && <p className="mt-0.5 text-[10px] text-muted line-clamp-2">{ev.description}</p>}
                </div>
                <span className="chip bg-tint-violet text-accent-violet">{eventType(ev)}</span>
                <span className={`chip ${ev.active ? 'bg-tint-emerald text-accent-emerald' : 'bg-panel text-muted'}`}>
                  {ev.active ? 'مفعّلة' : 'موقوفة'}
                </span>
                <button className="text-accent-sky" onClick={() => setEditEvent(ev)}>تعديل</button>
                <button className="text-accent-red" onClick={() => run('admin_save_event', {
                  p_token: sessionToken(), p_id: ev.id, p_title: ev.title, p_description: ev.description,
                  p_sort: ev.sort, p_active: !ev.active, p_event_type: ev.event_type ?? 'vote',
                }, ev.active ? 'تم إيقاف الفعالية' : 'تم تفعيل الفعالية')}>{ev.active ? 'إيقاف' : 'تفعيل'}</button>
              </div>
            ))}
          </div>
        </div>
      )}

      {tab === 'rules' && (
        <div className="space-y-4">
          <div className="glass rounded-2xl p-4">
            <h3 className="text-sm font-extrabold mb-3">الأرقام والمكافآت</h3>
            <div className="grid gap-3 sm:grid-cols-2">
              <div><label>الهدف اليومي</label>
                <input type="number" value={goals.daily} onChange={(e) => setGoals({ ...goals, daily: e.target.value })} /></div>
              <div><label>شرط الأسبوع الناجح</label>
                <input type="number" value={goals.weekly} onChange={(e) => setGoals({ ...goals, weekly: e.target.value })} /></div>
            </div>
            <button className="btn btn-primary mt-3 text-xs" onClick={() => run('admin_save_setting', {
              p_token: sessionToken(), p_key: 'goals',
              p_value: { daily_goal: Number(goals.daily), weekly_goal: Number(goals.weekly) },
            }, 'تم حفظ الأرقام')}>حفظ الأرقام</button>
            <div className="mt-4 grid gap-2 sm:grid-cols-2">
              {data.card_rewards.map((c) => <RewardEditor key={c.position} card={c} onSave={(reward) =>
                run('admin_save_card_reward', { p_token: sessionToken(), p_position: c.position, p_reward: reward }, 'تم حفظ المكافأة')} />)}
            </div>
          </div>
          <div className="glass rounded-2xl p-4">
            <div className="flex items-center justify-between mb-3">
              <h3 className="text-sm font-extrabold">الأوسمة</h3>
              <button className="btn btn-primary text-xs" onClick={() => setEditBadge('new')}>+ وسام</button>
            </div>
            <div className="space-y-1.5">
              {data.badges.map((b) => (
                <div key={b.id} className="flex items-center gap-2 rounded-lg bg-panel p-2 text-xs">
                  <span className={b.active ? '' : 'opacity-50'}><BadgeIcon icon={b.icon} size={16} /></span>
                  <span className={`font-bold flex-1 ${b.active ? '' : 'opacity-50'}`}>
                    {b.name}
                    {b.reward && <span className="mr-2 text-[10px] font-normal text-accent-amber">جائزة: {b.reward}</span>}
                  </span>
                  <span className="text-faint">{conditionLabels[b.condition_type]} — {b.condition_value}</span>
                  <button className="text-accent-sky" onClick={() => setEditBadge(b)}>تعديل</button>
                  {b.active && <button className="text-accent-red" onClick={() => run('admin_delete_badge', { p_token: sessionToken(), p_id: b.id }, 'تم تعطيل الوسام')}><Trash2 size={14} /></button>}
                </div>
              ))}
            </div>
          </div>
        </div>
      )}

      {/* الأفراد */}
      {tab === 'members' && (
        <div className="space-y-4">
          <div className="glass rounded-2xl p-4 max-w-xl">
            <h3 className="text-sm font-extrabold mb-3">إضافة فرد</h3>
            <div className="grid gap-3 sm:grid-cols-2">
              <div><label>الاسم</label><input value={newMember.name} onChange={(e) => setNewMember({ ...newMember, name: e.target.value })} /></div>
              <div><label>رقم سري من 4 أرقام</label>
                <input inputMode="numeric" type="password" value={newMember.pin} onChange={(e) => setNewMember({ ...newMember, pin: e.target.value.replace(/\D/g, '').slice(0, 4) })} /></div>
            </div>
            <button className="btn btn-primary mt-3 text-xs" onClick={() => {
              run('admin_add_member', { p_token: sessionToken(), p_name: newMember.name, p_pin: newMember.pin }, 'أُضيف الفرد')
              setNewMember({ name: '', pin: '' })
            }}><UserPlus size={15} /> إضافة</button>
          </div>
          <div className="glass rounded-2xl p-4">
            {data.members.map((m) => (
              <div key={m.id} className="flex flex-wrap items-center gap-2 border-b border-line py-3 text-xs last:border-0">
                <span className="font-bold flex-1">{m.name} {m.is_admin && <span className="chip bg-tint-amber text-accent-amber mr-2">الإدارة</span>}</span>
                {m.locked && <span className="chip bg-tint-red text-accent-red">مقفل</span>}
                <span className={`chip ${m.active ? 'bg-tint-emerald text-accent-emerald' : 'bg-panel text-muted'}`}>
                  {m.active ? 'نشط' : 'موقوف'}
                </span>
                <button className="btn btn-ghost text-[11px] px-2 py-1" onClick={() => { setEditMember({ id: m.id, name: m.name }); setMemberName(m.name) }}>تغيير الاسم</button>
                <button className="btn btn-ghost text-[11px] px-2 py-1" onClick={() => setResetFor({ id: m.id, name: m.name })}>إعادة الرقم السري</button>
                <button className="btn btn-ghost text-[11px] px-2 py-1" onClick={() => run('admin_toggle_member', {
                  p_token: sessionToken(), p_member_id: m.id, p_active: !m.active,
                }, 'تم التعديل')}>{m.active ? 'إيقاف' : 'تشغيل'}</button>
              </div>
            ))}
          </div>
        </div>
      )}

      {/* الأرشيف */}
      {tab === 'archive' && (
        <div className="space-y-4">
          <div className="glass rounded-2xl p-4">
            <h3 className="text-sm font-extrabold mb-2">إدارة المواسم (يدويًا)</h3>
            <p className="text-[11px] text-muted mb-3">
              الموسم لا يتغير تلقائيًا. النقاط تبقى في موسم واحد حتى تقرر أنت بدء موسم جديد. عند بدء موسم جديد يُؤرشف الحالي ويُحفظ ترتيبه.
            </p>
            {(() => {
              const cur = data.seasons.find((s: SeasonRow) => !s.archived)
              return cur ? (
                <div className="rounded-xl border border-tint-sky bg-tint-sky p-3 text-xs mb-3">
                  <p className="font-bold text-accent-sky">الموسم الحالي: {cur.label}</p>
                  <p className="text-muted mt-1">من {cur.start} إلى {cur.end}</p>
                </div>
              ) : <p className="text-xs text-accent-red mb-3">لا يوجد موسم حالي.</p>
            })()}
            <div className="grid gap-3 sm:grid-cols-2 max-w-xl">
              <div><label>اسم الموسم الجديد</label><input value={newSeason.label} onChange={(e) => setNewSeason({ ...newSeason, label: e.target.value })} /></div>
              <div><label>تاريخ البدء (يوم إغلاق الموسم الحالي)</label><input type="date" value={newSeason.start} onChange={(e) => setNewSeason({ ...newSeason, start: e.target.value })} /></div>
            </div>
            <button className="btn btn-primary mt-3 text-xs" onClick={() => {
              if (!confirm('سيُغلق الموسم الحالي ويُبدأ موسم جديد من هذا التاريخ. هل أنت متأكد؟')) return
              run('admin_start_new_season', { p_token: sessionToken(), p_label: newSeason.label, p_start: newSeason.start }, 'تم بدء الموسم الجديد')
            }}>بدء موسم جديد وأرشفة الحالي</button>
          </div>

          <div className="glass rounded-2xl p-4">
            <h3 className="text-sm font-extrabold mb-3">المواسم المؤرشفة</h3>
            {data.seasons.filter((s: SeasonRow) => s.archived).length === 0 && <p className="text-sm text-muted">لا توجد مواسم مؤرشفة بعد.</p>}
            {data.seasons.filter((s: SeasonRow) => s.archived).map((s: SeasonRow) => (
              <div key={s.key} className="border-b border-line py-3 last:border-0">
                <div className="flex items-center justify-between text-sm">
                  <span className="font-bold">موسم {s.label}</span>
                  <span className="text-xs text-accent-emerald">البطل: {s.champion ?? '—'}</span>
                </div>
                <p className="text-[11px] text-faint mb-2">من {s.start} إلى {s.end}</p>
                <div className="space-y-1">
                  {(s.snapshot ?? []).map((r) => (
                    <p key={r.member_id} className="text-[11px] text-muted">#{r.rank} {r.name} — {r.points} نقطة</p>
                  ))}
                </div>
              </div>
            ))}
          </div>
        </div>
      )}
      {/* نوافذ التعديل */}
      {rejectFor && (
        <Modal title={`رفض طلب ${rejectFor.name}`} onClose={() => setRejectFor(null)}>
          <div className="space-y-3">
            <p className="text-xs text-muted">سبب قصير يراه العضو في سجله:</p>
            <input value={rejectReason} onChange={(e) => setRejectReason(e.target.value)} placeholder="مثال: لم يتحقق الشرط" />
            <button className="btn btn-danger w-full" onClick={() => {
              run('review_request', {
                p_token: sessionToken(), p_request_id: rejectFor.id, p_approve: false, p_reason: rejectReason,
              }, 'تم رفض الطلب')
              setRejectFor(null)
            }}>تأكيد الرفض</button>
          </div>
        </Modal>
      )}

      {editTask && (
        <TaskEditor categoryId={editTask.categoryId} task={editTask.task} onClose={() => setEditTask(null)}
          onSave={async ({ p_mode, p_day, p_week_start, ...fields }) => {
            try {
              // admin_save_task يقبل 7 معاملات فقط؛ معاملات الجدولة تُرسل لدالة منفصلة.
              const id = await rpc<string>('admin_save_task', { p_token: sessionToken(), ...fields })
              await rpc('admin_set_task_schedule', {
                p_token: sessionToken(), p_task_id: id,
                p_mode, p_day: p_day || null, p_week_start: p_week_start || null,
              })
              toast('تم حفظ المهمة وجدولتها')
              setEditTask(null)
              await load()
            } catch (e) { toast((e as Error).message, 'error') }
          }} />
      )}

      {editLevel && (
        <LevelEditor kind={editLevel.kind} level={editLevel.level} onClose={() => setEditLevel(null)}
          onSave={(f) => {
            run('admin_save_level', { p_token: sessionToken(), ...f }, 'تم حفظ المستوى')
            setEditLevel(null)
          }} />
      )}

      {editChallenge && (
        <ChallengeEditor challenge={editChallenge === 'new' ? undefined : editChallenge} onClose={() => setEditChallenge(null)}
          onSave={(f) => {
            run('admin_save_challenge', { p_token: sessionToken(), ...f }, 'تم حفظ التحدي')
            setEditChallenge(null)
          }} />
      )}

      {editBadge && (
        <BadgeEditor badge={editBadge === 'new' ? undefined : editBadge} categories={data.categories} tasks={data.categories.flatMap((c) => c.tasks)}
          onClose={() => setEditBadge(null)} onSave={(f) => {
            run('admin_save_badge', { p_token: sessionToken(), ...f }, 'تم حفظ الوسام')
            setEditBadge(null)
          }} />
      )}

      {editEvent && (
        <EventEditor event={editEvent === 'new' ? undefined : editEvent} onClose={() => setEditEvent(null)}
          onSave={(f) => {
            run('admin_save_event', { p_token: sessionToken(), ...f }, 'تم حفظ الفعالية')
            setEditEvent(null)
          }} />
      )}

      {editMember && (
        <Modal title={`تغيير اسم ${editMember.name}`} onClose={() => setEditMember(null)}>
          <div className="space-y-3">
            <p className="text-xs text-muted">اكتب الاسم الجديد كما تريد أن يظهر للعائلة في الترتيب والفعاليات.</p>
            <input value={memberName} onChange={(e) => setMemberName(e.target.value)} />
            <button className="btn btn-primary w-full" onClick={() => {
              run('admin_rename_member', { p_token: sessionToken(), p_member_id: editMember.id, p_name: memberName }, 'تم تغيير الاسم')
              setEditMember(null)
            }}>حفظ الاسم</button>
          </div>
        </Modal>
      )}

      {resetFor && (
        <Modal title={`إعادة رقم ${resetFor.name}`} onClose={() => setResetFor(null)}>
          <div className="space-y-3">
            <p className="text-xs text-muted">رقم جديد من 4 أرقام. ستنتهي جلسة العضو ويحتاج تسجيل دخول من جديد.</p>
            <input inputMode="numeric" type="password" value={resetPin} onChange={(e) => setResetPin(e.target.value.replace(/\D/g, '').slice(0, 4))} />
            <button className="btn btn-primary w-full" onClick={() => {
              run('admin_reset_pin', { p_token: sessionToken(), p_member_id: resetFor.id, p_pin: resetPin }, 'تم تغيير الرقم السري')
              setResetFor(null); setResetPin('')
            }}>حفظ</button>
          </div>
        </Modal>
      )}
    </div>
  )
}

/** يقرأ الرمز من التخزين المحلي عند كل استدعاء */
function sessionToken() {
  try { return (JSON.parse(localStorage.getItem('family-challenge-session') ?? '{}') as { token: string }).token }
  catch { return '' }
}

function RewardEditor({ card, onSave }: { card: { position: number; name: string; reward: string }; onSave: (v: string) => void }) {
  const [v, setV] = useState(card.reward)
  return <div className="rounded-xl bg-panel p-3">
    <label>بطاقة {card.name}</label>
    <div className="flex gap-2 mt-1">
      <input value={v} onChange={(e) => setV(e.target.value)} />
      <button className="btn btn-primary text-xs px-3" onClick={() => onSave(v)}>حفظ</button>
    </div>
  </div>
}

function TaskEditor({ categoryId, task, onClose, onSave }: {
  categoryId: string; task?: AdminTask; onClose: () => void; onSave: (f: TaskForm) => void
}) {
  const [name, setName] = useState(task?.name ?? '')
  const [points, setPoints] = useState(String(task?.points ?? 30))
  const [mode, setMode] = useState<'always' | 'day' | 'week'>(
    task?.days?.length ? 'day' : task?.weeks?.length ? 'week' : 'always',
  )
  const [day, setDay] = useState(task?.days?.[0] ?? todayKey())
  const [week, setWeek] = useState(task?.weeks?.[0] ?? weekStart(todayKey()))
  return <Modal title={task ? 'تعديل مهمة' : 'مهمة جديدة'} onClose={onClose}>
    <div className="space-y-3">
      <div><label>اسم المهمة</label><input value={name} onChange={(e) => setName(e.target.value)} /></div>
      <div><label>النقاط (سالب للأعمال السلبية)</label>
        <input type="number" value={points} onChange={(e) => setPoints(e.target.value)} /></div>
      <div><label>تحديد الموعد</label>
        <select value={mode} onChange={(e) => setMode(e.target.value as typeof mode)}>
          <option value="always">متاحة كل يوم</option>
          <option value="day">يوم محدد فقط</option>
          <option value="week">أسبوع محدد فقط</option>
        </select>
      </div>
      {mode === 'day' && (
        <div><label>اليوم المسموح</label>
          <input type="date" value={day} onChange={(e) => setDay(e.target.value)} /></div>
      )}
      {mode === 'week' && (
        <div>
          <label>الأسبوع المسموح (يبدأ الأحد)</label>
          <input type="date" value={week} onChange={(e) => setWeek(weekStart(e.target.value))} />
          <p className="mt-1 text-[10px] text-faint">يُحوَّل تلقائيًا إلى بداية الأسبوع الذي يبدأ يوم الأحد.</p>
        </div>
      )}
      <button className="btn btn-primary w-full" onClick={() => onSave({
        p_id: task?.id ?? null, p_category_id: categoryId, p_name: name,
        p_points: Number(points), p_sort: task?.sort ?? 0, p_active: task?.active ?? true,
        p_mode: mode, p_day: mode === 'day' ? day : null,
        p_week_start: mode === 'week' ? week : null,
      })}>حفظ</button>
    </div>
  </Modal>
}

function LevelEditor({ kind, level, onClose, onSave }: {
  kind: 'sleep' | 'food'; level?: Level & { sort: number; active: boolean }
  onClose: () => void; onSave: (f: Record<string, unknown>) => void
}) {
  const [name, setName] = useState(level?.name ?? '')
  const [points, setPoints] = useState(String(level?.points ?? 30))
  const [cutoff, setCutoff] = useState(level?.cutoff ?? '')
  return <Modal title={level ? 'تعديل مستوى' : `مستوى ${kind === 'sleep' ? 'نوم' : 'أكل'} جديد`} onClose={onClose}>
    <div className="space-y-3">
      <div><label>الاسم</label><input value={name} onChange={(e) => setName(e.target.value)} /></div>
      <div><label>النقاط</label><input type="number" value={points} onChange={(e) => setPoints(e.target.value)} /></div>
      {kind === 'sleep' && <div><label>آخر ساعة (اختياري)</label><input type="time" value={cutoff} onChange={(e) => setCutoff(e.target.value)} /></div>}
      <button className="btn btn-primary w-full" onClick={() => onSave({
        p_kind: kind, p_id: level?.id ?? null, p_name: name, p_points: Number(points),
        p_cutoff: cutoff || null, p_sort: level?.sort ?? 0, p_active: level?.active ?? true,
      })}>حفظ</button>
    </div>
  </Modal>
}

function ChallengeEditor({ challenge, onClose, onSave }: {
  challenge?: AdminChallenge; onClose: () => void; onSave: (f: Record<string, unknown>) => void
}) {
  const [title, setTitle] = useState(challenge?.title ?? '')
  const [description, setDescription] = useState(challenge?.description ?? '')
  const [points, setPoints] = useState(String(challenge?.points ?? 100))
  return <Modal title={challenge ? 'تعديل تحدٍ' : 'تحدٍ جديد'} onClose={onClose}>
    <div className="space-y-3">
      <div><label>العنوان</label><input value={title} onChange={(e) => setTitle(e.target.value)} /></div>
      <div><label>الشرح</label><textarea value={description} onChange={(e) => setDescription(e.target.value)} /></div>
      <div><label>النقاط</label><input type="number" value={points} onChange={(e) => setPoints(e.target.value)} /></div>
      <button className="btn btn-primary w-full" onClick={() => onSave({
        p_id: challenge?.id ?? null, p_title: title, p_description: description,
        p_points: Number(points), p_sort: challenge?.sort ?? 0, p_active: challenge?.active ?? true,
      })}>حفظ</button>
    </div>
  </Modal>
}

function EventEditor({ event, onClose, onSave }: {
  event?: import('../lib/types').AdminSeasonEvent; onClose: () => void; onSave: (f: Record<string, unknown>) => void
}) {
  const [title, setTitle] = useState(event?.title ?? '')
  const [description, setDescription] = useState(event?.description ?? '')
  const [type, setType] = useState(event?.event_type ?? 'vote')
  const [sort, setSort] = useState(String(event?.sort ?? 0))
  const [active, setActive] = useState(event?.active ?? true)
  return <Modal title={event ? 'تعديل الفعالية' : 'فعالية جديدة'} onClose={onClose}>
    <div className="space-y-3">
      <div><label>عنوان الفعالية</label><input value={title} onChange={(e) => setTitle(e.target.value)} placeholder="مثال: اختيار نزهة العائلة" /></div>
      <div><label>نوع الفعالية</label>
        <select value={type} onChange={(e) => setType(e.target.value)}>
          <option value="vote">تصويت لعضو (يظهر للأعضاء للتصويت)</option>
          <option value="info">معلومة للعائلة (بدون تصويت)</option>
        </select>
      </div>
      <div><label>الوصف (ما تريد أن تعرفه العائلة)</label>
        <textarea value={description} onChange={(e) => setDescription(e.target.value)} placeholder="اكتب تفاصيل الفعالية أو ما المطلوب من العائلة" /></div>
      <div className="grid grid-cols-2 gap-3">
        <div><label>الترتيب</label><input type="number" value={sort} onChange={(e) => setSort(e.target.value)} /></div>
        <label className="flex items-center gap-2 pt-6 text-xs"><input type="checkbox" checked={active} onChange={(e) => setActive(e.target.checked)} /> مفعّلة</label>
      </div>
      <button className="btn btn-primary w-full" onClick={() => onSave({
        p_id: event?.id ?? null, p_title: title, p_description: description,
        p_sort: Number(sort), p_active: active, p_event_type: type,
      })}>حفظ</button>
    </div>
  </Modal>
}

function BadgeEditor({ badge, categories, tasks, onClose, onSave }: {
  badge?: AdminBadge; categories: AdminCategory[]; tasks: AdminTask[]
  onClose: () => void; onSave: (f: Record<string, unknown>) => void
}) {
  const [name, setName] = useState(badge?.name ?? '')
  const [icon, setIcon] = useState<string>(badge?.icon ?? 'Star')
  const [reward, setReward] = useState(badge?.reward ?? '')
  const [type, setType] = useState(badge?.condition_type ?? 'total_points')
  const [value, setValue] = useState(String(badge?.condition_value ?? 10))
  const [ref, setRef] = useState(badge?.condition_ref ?? '')
  const needsCategory = type === 'category_count'
  const needsTask = type === 'task_count'
  return <Modal title={badge ? 'تعديل وسام' : 'وسام جديد'} onClose={onClose}>
    <div className="space-y-3">
      <div className="grid grid-cols-2 gap-3">
        <div><label>الاسم</label><input value={name} onChange={(e) => setName(e.target.value)} /></div>
        <div><label>الأيقونة</label>
          <select value={icon} onChange={(e) => setIcon(e.target.value)}>
            {BADGE_ICONS.map((k) => <option key={k} value={k}>{badgeIconLabel[k]}</option>)}
          </select>
        </div>
      </div>
      <div><label>نوع الشرط</label>
        <select value={type} onChange={(e) => { setType(e.target.value); setRef('') }}>
          {Object.entries(conditionLabels).map(([k, v]) => <option key={k} value={k}>{v}</option>)}
        </select>
      </div>
      {needsCategory && <div><label>التصنيف</label>
        <select value={ref} onChange={(e) => setRef(e.target.value)}>
          <option value="">اختر…</option>
          {categories.map((c) => <option key={c.id} value={c.id}>{c.name}</option>)}
        </select></div>}
      {needsTask && <div><label>المهمة</label>
        <select value={ref} onChange={(e) => setRef(e.target.value)}>
          <option value="">اختر…</option>
          {tasks.map((t) => <option key={t.id} value={t.id}>{t.name}</option>)}
        </select></div>}
      <div><label>الرقم المطلوب</label><input type="number" value={value} onChange={(e) => setValue(e.target.value)} /></div>
      <div><label>جائزة بسيطة (اختياري)</label>
        <input value={reward} onChange={(e) => setReward(e.target.value)} placeholder="مثال: اختيار فيلم العائلة" /></div>
      <button className="btn btn-primary w-full" onClick={() => onSave({
        p_id: badge?.id ?? null, p_name: name, p_symbol: icon, p_icon: icon, p_reward: reward,
        p_condition_type: type, p_condition_value: Number(value), p_condition_ref: ref || null,
        p_sort: badge?.sort ?? 0, p_active: badge?.active ?? true,
      })}>حفظ</button>
    </div>
  </Modal>
}

