import { createContext, useContext, useEffect, useState, type ReactNode } from 'react'
import * as api from '../lib/api'
import type { AbsUser } from '../lib/types'

interface AuthApi {
  user: AbsUser | null
  booted: boolean
  login: (username: string, password: string) => Promise<void>
  logout: () => void
}

const Ctx = createContext<AuthApi | null>(null)
export function useAuth() {
  const v = useContext(Ctx)
  if (!v) throw new Error('useAuth must be used within AuthProvider')
  return v
}

export function AuthProvider({ children }: { children: ReactNode }) {
  const [user, setUser] = useState<AbsUser | null>(api.getSavedUser())
  const [booted, setBooted] = useState(false)

  // Auto-login: if a token is stored, validate it against the server on boot.
  useEffect(() => {
    let cancelled = false
    ;(async () => {
      if (api.getToken()) {
        try {
          const u = await api.me()
          if (!cancelled) setUser(u)
        } catch {
          if (!cancelled) { api.clearSession(); setUser(null) }
        }
      }
      if (!cancelled) setBooted(true)
    })()
    return () => { cancelled = true }
  }, [])

  const value: AuthApi = {
    user,
    booted,
    login: async (username, password) => {
      const u = await api.login(username, password)
      setUser(u)
    },
    logout: () => { api.clearSession(); setUser(null) }
  }
  return <Ctx.Provider value={value}>{children}</Ctx.Provider>
}
