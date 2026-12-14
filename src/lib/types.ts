export type Card = { position: number; name: string; reward: string }
export type Task = { id: string; name: string; points: number }
export type Category = { id: string; name: string; tasks: Task[] }
export type Level = { id: string; name: string; points: number; cutoff: string | null }
export type Challenge = { id: string; title: string; description: string; points: number }
export type Badge = {
  id: string; name: string; symbol: string; icon: string; reward: string
  condition_type: string; condition_text: string
  target: number; progress: number; unlocked: boolean
}
export type EventVote = { member_id: string; name: string; votes: number }
export type SeasonalEvent = {
  id: string; title: string; description: string; event_type: string; sort: number
  my_vote: string | null; votes: EventVote[]
}
export type PodiumRow = { member_id: string; name: string; points: number; rank: number }
export type RequestRow = {
  id: string; kind: string; name: string; day: string; points: number
  status: string; reason: string | null; created_at: string
}
export type PointLogRow = {
  id: string; day: string; delta: number; reason: string; kind: string; created_at: string
}

export type Dashboard = {
  me: { id: string; name: string; is_admin: boolean }
  today: string
  settings: Record<string, { daily_goal: number; weekly_goal: number }>
  cards: Card[]
  lit_count: number
  badges: Badge[]
  just_unlocked: Array<{ id: string; name: string; symbol: string }>
  podium: PodiumRow[]
  totals: {
    today: number; week: number; season: number; daily_goal: number; weekly_goal: number
    remaining_day: number; remaining_week: number
    week_start: string; week_end: string; week_final: boolean
    season_start: string; season_end: string; season_label: string
  }
  categories: Category[]
  sleep_levels: Level[]
  food_levels: Level[]
  challenges: Challenge[]
  requests: RequestRow[]
  point_log: PointLogRow[]
  pending_count: number
  active_members: Array<{ id: string; name: string }>
  season_events: SeasonalEvent[]
}

export type AdminMember = {
  id: string; name: string; is_admin: boolean; active: boolean; locked: boolean
}
export type PendingRow = {
  id: string; member_id: string; member_name: string; kind: string
  name: string; day: string; points: number; created_at: string
}
export type AdminTask = {
  id: string; name: string; points: number; sort: number; active: boolean
  days: string[]; weeks: string[]
}
export type AdminCategory = { id: string; name: string; active: boolean; tasks: AdminTask[] }
export type AdminChallenge = {
  id: string; title: string; description: string; points: number
  sort: number; active: boolean; days: string[]
}
export type AdminBadge = {
  id: string; name: string; symbol: string; icon: string; reward: string
  condition_type: string; condition_value: number; condition_ref: string | null
  sort: number; active: boolean
}
export type SeasonRow = {
  key: string; start: string; end: string; label: string; archived: boolean
  champion: string | null; snapshot: Array<{ member_id: string; name: string; points: number; rank: number }>
}
export type AdminSeasonEvent = {
  id: string; title: string; description: string; event_type: string; sort: number; active: boolean
}

export type AdminData = {
  members: AdminMember[]
  pending: PendingRow[]
  requests: Array<{
    id: string; member_name: string; kind: string; name: string; day: string
    points: number; status: string; reason: string | null
  }>
  categories: AdminCategory[]
  challenges: AdminChallenge[]
  sleep_levels: Array<Level & { sort: number; active: boolean }>
  food_levels: Array<Level & { sort: number; active: boolean }>
  settings: Record<string, { daily_goal: number; weekly_goal: number }>
  card_rewards: Card[]
  badges: AdminBadge[]
  seasons: SeasonRow[]
  season_events: AdminSeasonEvent[]
}
