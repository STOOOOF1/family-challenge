import { createContext, useCallback, useContext, useEffect, useState, type ReactNode } from 'react'
import {
  Award, BookOpen, Flame, Gift, Heart, Lock, Medal, Monitor, Moon, Sparkles,
  Star, Sun, Trophy, X, Zap, type LucideIcon,
} from 'lucide-react'
import type { Card } from '../lib/types'

/* --------------------------------------------------------- أيقونات الأوسمة */
export const BADGE_ICONS = [
  'Star', 'Trophy', 'Medal', 'Award', 'Flame', 'Heart',
  'BookOpen', 'Moon', 'Sun', 'Zap', 'Gift', 'Sparkles',
] as const
export type BadgeIconName = (typeof BADGE_ICONS)[number]

const badgeIconMap: Record<string, LucideIcon> = {
  Star, Trophy, Medal, Award, Flame, Heart,
  BookOpen, Moon, Sun, Zap, Gift, Sparkles,
}

export const badgeIconLabel: Record<BadgeIconName, string> = {
  Star: 'نجمة', Trophy: 'كأس', Medal: 'ميدالية', Award: 'شهادة', Flame: 'لهب', Heart: 'قلب',
  BookOpen: 'كتاب', Moon: 'قمر', Sun: 'شمس', Zap: 'برق', Gift: 'هدية', Sparkles: 'بريق',
}

export function BadgeIcon({ icon, size = 20 }: { icon: string; size?: number }) {
  const Icon = badgeIconMap[icon] ?? Star
  return (
    <span className="grid h-9 w-9 shrink-0 place-items-center rounded-full border border-tint-amber bg-tint-amber text-accent-amber">
      <Icon size={size} />
    </span>
  )
}

/* ------------------------------------------------------------- الثيم */
export type Theme = 'light' | 'dark' | 'auto'
type ThemeCtx = { theme: Theme; resolved: 'light' | 'dark'; setTheme: (t: Theme) => void }
const ThemeContext = createContext<ThemeCtx>({
  theme: 'auto', resolved: 'light', setTheme: () => {},
})
export const useTheme = () => useContext(ThemeContext)
const THEME_KEY = 'family-challenge-theme'

export function ThemeProvider({ children }: { children: ReactNode }) {
  const [theme, setThemeState] = useState<Theme>(() => {
    const saved = localStorage.getItem(THEME_KEY)
    return saved === 'light' || saved === 'dark' || saved === 'auto' ? saved : 'auto'
  })
  const [systemDark, setSystemDark] = useState(
    () => window.matchMedia('(prefers-color-scheme: dark)').matches,
  )

  useEffect(() => {
    const mq = window.matchMedia('(prefers-color-scheme: dark)')
    const onChange = (e: MediaQueryListEvent) => setSystemDark(e.matches)
    mq.addEventListener('change', onChange)
    return () => mq.removeEventListener('change', onChange)
  }, [])

  const resolved: 'light' | 'dark' = theme === 'auto' ? (systemDark ? 'dark' : 'light') : theme

  useEffect(() => {
    document.documentElement.dataset.theme = resolved
  }, [resolved])

  const setTheme = useCallback((t: Theme) => {
    setThemeState(t)
    localStorage.setItem(THEME_KEY, t)
  }, [])

  return <ThemeContext.Provider value={{ theme, resolved, setTheme }}>{children}</ThemeContext.Provider>
}

const themeLabel: Record<Theme, string> = { light: 'فاتح', dark: 'داكن', auto: 'تلقائي' }
const themeOrder: Theme[] = ['light', 'dark', 'auto']

export function ThemeToggle({ compact = false }: { compact?: boolean }) {
  const { theme, resolved, setTheme } = useTheme()
  const next = themeOrder[(themeOrder.indexOf(theme) + 1) % themeOrder.length]
  const Icon = theme === 'light' ? Sun : theme === 'dark' ? Moon : Monitor
  return (
    <button
      className={`btn btn-ghost ${compact ? 'h-9 w-9 !p-0' : 'text-xs px-3'}`}
      onClick={() => setTheme(next)}
      title={`المظهر الحالي: ${themeLabel[theme]}${theme === 'auto' ? ` (${themeLabel[resolved]})` : ''} — اضغط لـ ${themeLabel[next]}`}
      aria-label="تغيير المظهر"
    >
      <Icon size={17} />
      {!compact && <span>{themeLabel[theme]}</span>}
    </button>
  )
}

type ToastKind = 'ok' | 'error' | 'info'
type ToastItem = { id: number; msg: string; kind: ToastKind }
const ToastCtx = createContext<(msg: string, kind?: ToastKind) => void>(() => {})

export const useToast = () => useContext(ToastCtx)

export function ToastProvider({ children }: { children: ReactNode }) {
  const [items, setItems] = useState<ToastItem[]>([])
  const toast = useCallback((msg: string, kind: ToastKind = 'ok') => {
    const id = Date.now() + Math.random()
    setItems((prev) => [...prev, { id, msg, kind }])
    window.setTimeout(() => setItems((prev) => prev.filter((t) => t.id !== id)), 3800)
  }, [])
  return (
    <ToastCtx.Provider value={toast}>
      {children}
      <div className="fixed inset-x-0 top-3 z-[90] flex flex-col items-center gap-2 px-3">
        {items.map((t) => (
          <div key={t.id} className={`max-w-md w-full rounded-xl px-4 py-3 text-sm font-bold shadow-xl border backdrop-blur ${
            t.kind === 'error' ? 'bg-red-950/90 border-red-500/40 text-red-100'
              : t.kind === 'info' ? 'bg-slate-900/90 border-sky-400/30 text-sky-100'
                : 'bg-emerald-950/90 border-tint-emerald text-emerald-100'}`}>
            {t.msg}
          </div>
        ))}
      </div>
    </ToastCtx.Provider>
  )
}

export function Confetti({ seed }: { seed: number }) {
  const colors = ['#f472b6', '#fbbf24', '#34d399', '#38bdf8', '#a78bfa', '#fb7185']
  const pieces = Array.from({ length: 70 }, (_, i) => {
    const rand = (n: number) => ((Math.sin((i + 1) * (seed + 3) * n) + 1) / 2)
    return {
      left: `${rand(12.9898) * 100}%`,
      background: colors[i % colors.length],
      animationDelay: `${rand(78.233) * 0.9}s`,
      animationDuration: `${2 + rand(45.164) * 1.6}s`,
      transform: `rotate(${rand(4.141) * 180}deg)`,
      borderRadius: i % 3 === 0 ? '50%' : '2px',
    }
  })
  return <>{pieces.map((p, i) => <span key={i} className="confetti-piece" style={p} />)}</>
}

export function Modal({ title, onClose, children, wide = false }: {
  title: string; onClose: () => void; children: ReactNode; wide?: boolean
}) {
  useEffect(() => {
    const fn = (e: KeyboardEvent) => e.key === 'Escape' && onClose()
    window.addEventListener('keydown', fn)
    return () => window.removeEventListener('keydown', fn)
  }, [onClose])
  return (
    <div className="fixed inset-0 z-[70] flex items-end sm:items-center justify-center bg-overlay p-0 sm:p-4" onMouseDown={onClose}>
      <div className={`glass w-full ${wide ? 'max-w-3xl' : 'max-w-lg'} max-h-[92vh] overflow-y-auto rounded-t-3xl sm:rounded-2xl p-5`}
        onMouseDown={(e) => e.stopPropagation()}>
        <div className="flex items-center justify-between mb-4">
          <h3 className="text-lg font-extrabold">{title}</h3>
          <button className="rounded-lg p-1 hover:bg-panel" onClick={onClose} aria-label="إغلاق"><X size={20} /></button>
        </div>
        {children}
      </div>
    </div>
  )
}

const matClass = ['mat-1', 'mat-2', 'mat-3', 'mat-4']

export function CardView({ card, lit }: { card: Card; lit: boolean }) {
  return (
    <div className={`card-mat ${matClass[card.position - 1]} ${lit ? '' : 'dark'}`}>
      <div className="relative z-10 flex h-full flex-col justify-between p-2 sm:p-2.5">
        <div className="flex items-start justify-between gap-1">
          <div className="min-w-0">
            <p className="text-[9px] font-bold opacity-70">بطاقة {card.position} / 4</p>
            <h4 className="truncate text-sm font-extrabold drop-shadow sm:text-base">{card.name}</h4>
          </div>
          {lit ? <span className="text-base animate-float">✦</span> : <Lock size={14} className="opacity-70" />}
        </div>
        <div className="flex items-end justify-between gap-2">
          <p className="line-clamp-2 text-[9px] font-bold leading-snug max-w-[76%] opacity-90">{card.reward || 'لا توجد مكافأة بعد'}</p>
          <span className="text-[9px] font-bold rounded-full bg-black/20 px-1.5 py-0.5 whitespace-nowrap">
            {lit ? 'مضيئة' : 'مطفأة'}
          </span>
        </div>
      </div>
    </div>
  )
}

export function Section({ title, action, children }: {
  title: string; action?: ReactNode; children: ReactNode
}) {
  return (
    <section className="glass rounded-2xl p-4 sm:p-5">
      <div className="flex items-center justify-between gap-2 mb-4">
        <h2 className="text-base sm:text-lg font-extrabold text-ink">{title}</h2>
        {action}
      </div>
      {children}
    </section>
  )
}

export function Loading() {
  return <div className="flex min-h-[60vh] items-center justify-center text-muted">
    <div className="animate-pulse text-center"><div className="text-4xl mb-2">✦</div>جارٍ التحميل…</div>
  </div>
}

