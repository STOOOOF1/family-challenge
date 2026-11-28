import { useEffect, useState } from 'react'
import { useNavigate } from 'react-router-dom'
import { rpc, writeSession, type Session } from '../lib/supabase'
import { useToast } from '../components/ui'

export default function Login() {
  const toast = useToast()
  const nav = useNavigate()
  const [needSetup, setNeedSetup] = useState<boolean | null>(null)
  const [name, setName] = useState('')
  const [pin, setPin] = useState('')
  const [confirm, setConfirm] = useState('')
  const [busy, setBusy] = useState(false)

  useEffect(() => {
    rpc<{ setup_needed: boolean }>('setup_state')
      .then((r) => setNeedSetup(r.setup_needed))
      .catch((e: Error) => toast(e.message, 'error'))
  }, [toast])

  const submit = async (e: React.FormEvent) => {
    e.preventDefault()
    if (!/^\d{4}$/.test(pin)) return toast('الرقم السري يجب أن يكون 4 أرقام', 'error')
    if (needSetup && pin !== confirm) return toast('تأكيد الرقم السري غير مطابق', 'error')
    setBusy(true)
    try {
      if (needSetup) await rpc('setup_admin', { p_name: name, p_pin: pin })
      const result = await rpc<Session>('login', { p_name: name, p_pin: pin })
      writeSession(result)
      toast(`أهلًا بك يا ${result.member.name}`)
      nav('/', { replace: true })
      window.location.reload()
    } catch (err) {
      toast((err as Error).message, 'error')
    } finally {
      setBusy(false)
    }
  }

  return (
    <div className="min-h-screen flex items-center justify-center p-4">
      <div className="w-full max-w-md">
        <div className="text-center mb-8">
          <div className="mx-auto mb-4 grid h-20 w-20 place-items-center rounded-3xl bg-gradient-to-br from-sky-500 to-cyan-300 text-4xl shadow-xl shadow-sky-500/20">✦</div>
          <h1 className="text-3xl font-extrabold text-white">تحدي العائلة</h1>
          <p className="text-slate-400 mt-2 text-sm">إنجازات صغيرة… بطاقات تضيء أسبوعًا بعد أسبوع</p>
        </div>

        {needSetup === null ? (
          <div className="glass rounded-2xl p-8 text-center text-slate-300 animate-pulse">جارٍ التجهيز…</div>
        ) : (
          <form onSubmit={submit} className="glass rounded-2xl p-6 space-y-4">
            <h2 className="text-xl font-extrabold text-white">
              {needSetup ? 'الإعداد الأول: حساب الإدارة' : 'تسجيل الدخول'}
            </h2>
            {needSetup && (
              <p className="text-xs leading-relaxed text-sky-200 bg-sky-500/10 border border-sky-400/20 rounded-xl p-3">
                أول تشغيل: أنشئ حساب الأم (هي الإدارة وهي تشارك في المنافسة). بعدها لن تظهر هذه الشاشة مرة أخرى.
              </p>
            )}
            <div>
              <label>الاسم</label>
              <input value={name} onChange={(e) => setName(e.target.value)} placeholder="اكتب اسمك" required autoComplete="username" />
            </div>
            <div>
              <label>الرقم السري (4 أرقام)</label>
              <input value={pin} onChange={(e) => setPin(e.target.value.replace(/\D/g, '').slice(0, 4))}
                inputMode="numeric" type="password" placeholder="••••" required autoComplete="current-password" />
            </div>
            {needSetup && (
              <div>
                <label>تأكيد الرقم السري</label>
                <input value={confirm} onChange={(e) => setConfirm(e.target.value.replace(/\D/g, '').slice(0, 4))}
                  inputMode="numeric" type="password" placeholder="••••" required />
              </div>
            )}
            <button className="btn btn-primary w-full" disabled={busy}>
              {busy ? 'انتظر…' : needSetup ? 'إنشاء الحساب والدخول' : 'دخول'}
            </button>
            {!needSetup && (
              <p className="text-[11px] text-slate-500 text-center leading-relaxed">
                إذا نسيت الرقم السري، اطلب من الإدارة إعادة تعيينه من لوحة الإدارة.
              </p>
            )}
          </form>
        )}
      </div>
    </div>
  )
}
