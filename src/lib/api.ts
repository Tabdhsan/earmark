// Earmark API client. All requests go to Earmark's OWN origin; the Express
// server (or the Vite dev proxy) reverse-proxies /api, /login and /s to the
// configured Audiobookshelf server. The browser never talks to ABS directly,
// so there is no CORS to fight.

import type { AbsLibrary, AbsLibraryItem, AbsMediaProgress, AbsUser } from './types'

const TOKEN_KEY = 'earmark.token'
const USER_KEY = 'earmark.user'
const SERVER_KEY = 'earmark.server'

export const DEFAULT_SERVER = 'http://100.96.209.127:13378'

export function getToken(): string | null {
  try { return localStorage.getItem(TOKEN_KEY) } catch { return null }
}
export function setToken(t: string) {
  try { localStorage.setItem(TOKEN_KEY, t) } catch { /* ignore */ }
}
export function clearSession() {
  try {
    localStorage.removeItem(TOKEN_KEY)
    localStorage.removeItem(USER_KEY)
  } catch { /* ignore */ }
}
export function getSavedUser(): AbsUser | null {
  try {
    const raw = localStorage.getItem(USER_KEY)
    return raw ? (JSON.parse(raw) as AbsUser) : null
  } catch { return null }
}
export function getServer(): string {
  try { return localStorage.getItem(SERVER_KEY) || DEFAULT_SERVER } catch { return DEFAULT_SERVER }
}
export function setServer(s: string) {
  try { localStorage.setItem(SERVER_KEY, s) } catch { /* ignore */ }
}

/** Query-string token for <audio>/<img> URLs that can't carry an Authorization header. */
export function tokenQS(): string {
  const t = getToken()
  return t ? `?token=${encodeURIComponent(t)}` : ''
}

function authHeaders(): Record<string, string> {
  const t = getToken()
  return t ? { Authorization: `Bearer ${t}` } : {}
}

async function req<T>(path: string, init?: RequestInit): Promise<T> {
  const res = await fetch(path, {
    ...init,
    headers: { 'Content-Type': 'application/json', ...authHeaders(), ...(init?.headers || {}) }
  })
  if (res.status === 401) {
    clearSession()
    throw new ApiError('Session expired — please sign in again.', 401)
  }
  if (!res.ok) {
    let msg = `Request failed (${res.status})`
    try { const body = await res.text(); if (body) msg = body } catch { /* ignore */ }
    throw new ApiError(msg, res.status)
  }
  const ct = res.headers.get('content-type') || ''
  if (ct.includes('application/json')) return (await res.json()) as T
  return (await res.text()) as unknown as T
}

export class ApiError extends Error {
  status: number
  constructor(message: string, status: number) {
    super(message)
    this.status = status
  }
}

export async function login(username: string, password: string): Promise<AbsUser> {
  const data = await req<{ user: AbsUser }>('/login', {
    method: 'POST',
    body: JSON.stringify({ username, password })
  })
  const user = data.user
  if (!user?.token) throw new ApiError('Login succeeded but no token was returned.', 500)
  setToken(user.token)
  try { localStorage.setItem(USER_KEY, JSON.stringify(user)) } catch { /* ignore */ }
  return user
}

/** Validate the stored token and refresh the cached user. Used for auto-login on boot. */
export async function me(): Promise<AbsUser> {
  const data = await req<{ user?: AbsUser } | AbsUser>('/api/me')
  const user = (data as { user?: AbsUser }).user ?? (data as AbsUser)
  try { localStorage.setItem(USER_KEY, JSON.stringify(user)) } catch { /* ignore */ }
  return user
}

export async function getLibraries(): Promise<AbsLibrary[]> {
  const data = await req<{ libraries: AbsLibrary[] }>('/api/libraries')
  return data.libraries || []
}

export async function getLibraryItems(libraryId: string): Promise<AbsLibraryItem[]> {
  // limit=0 returns the whole library. We sort client-side to avoid depending on
  // a particular ABS version's sort-param format (a bad sort param 400s the call).
  const data = await req<{ results: AbsLibraryItem[] }>(`/api/libraries/${libraryId}/items?limit=0`)
  const items = data.results || []
  return items.sort((a, b) =>
    (a.media?.metadata?.title || '').localeCompare(b.media?.metadata?.title || '')
  )
}

export async function getItem(id: string): Promise<AbsLibraryItem> {
  return req<AbsLibraryItem>(`/api/items/${id}?expanded=1`)
}

/** Progress map keyed by libraryItemId (from /api/me). */
export async function getProgressMap(): Promise<Record<string, AbsMediaProgress>> {
  const user = await me()
  const map: Record<string, AbsMediaProgress> = {}
  for (const p of user.mediaProgress || []) map[p.libraryItemId] = p
  return map
}

export async function getProgress(id: string): Promise<AbsMediaProgress | null> {
  try {
    return await req<AbsMediaProgress>(`/api/me/progress/${id}`)
  } catch (e) {
    if (e instanceof ApiError && e.status === 404) return null
    throw e
  }
}

export async function updateProgress(
  id: string,
  body: { currentTime: number; duration: number; progress?: number; isFinished?: boolean }
): Promise<void> {
  const progress = body.progress ?? (body.duration > 0 ? body.currentTime / body.duration : 0)
  await req(`/api/me/progress/${id}`, {
    method: 'PATCH',
    body: JSON.stringify({ ...body, progress })
  })
}

export async function createBookmark(id: string, time: number, title: string): Promise<void> {
  await req(`/api/me/item/${id}/bookmark`, {
    method: 'POST',
    body: JSON.stringify({ time: Math.floor(time), title })
  })
}

export interface FeedbackContext {
  version: string
  screen: string
  viewport: string
  book?: string
  position?: string
}

/** Files a Linear ticket through Earmark's own server. Returns its identifier, e.g. "PLA-123". */
export async function sendFeedback(message: string, context: FeedbackContext): Promise<string> {
  // Not req(): that signs the user out on a 401, and shows JSON errors raw.
  let res: Response
  try {
    res = await fetch('/earmark/feedback', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', ...authHeaders() },
      body: JSON.stringify({ message, context })
    })
  } catch {
    throw new ApiError("Couldn't reach the server. Check your connection and try again.", 0)
  }
  const body = (await res.json().catch(() => null)) as { identifier?: string; error?: string } | null
  if (!res.ok || !body?.identifier) {
    throw new ApiError(body?.error || `Couldn't send feedback (${res.status}).`, res.status)
  }
  return body.identifier
}

export function coverUrl(id: string): string {
  return `/api/items/${id}/cover${tokenQS()}`
}
