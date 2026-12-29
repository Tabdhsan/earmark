import { useState } from 'react'
import { useAuth } from '../auth/AuthContext'
import { DEFAULT_SERVER, getServer, setServer } from '../lib/api'
import { Book } from '../components/icons'

export default function Login() {
  const { login } = useAuth()
  const [server, setServerInput] = useState(getServer() || DEFAULT_SERVER)
  const [username, setUsername] = useState('')
  const [password, setPassword] = useState('')
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState<string | null>(null)

  async function submit(e: React.FormEvent) {
    e.preventDefault()
    setBusy(true); setError(null)
    setServer(server)
    try {
      await login(username.trim(), password)
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Login failed. Check your username and password.')
    } finally {
      setBusy(false)
    }
  }

  return (
    <div className="min-h-full flex flex-col items-center justify-center px-6 pt-safe pb-safe">
      <div className="w-full max-w-sm">
        <div className="flex flex-col items-center mb-8">
          <div className="w-16 h-16 rounded-2xl grid place-items-center mb-3"
            style={{ background: 'linear-gradient(135deg, var(--accent), var(--accent-2))' }}>
            <Book size={32} className="text-[#0b0f17]" />
          </div>
          <h1 className="text-2xl font-bold tracking-tight">Earmark</h1>
          <p className="text-sm" style={{ color: 'var(--text-dim)' }}>Your audiobook library</p>
        </div>

        <form onSubmit={submit} className="space-y-3">
          <Field label="Server">
            <input value={server} onChange={(e) => setServerInput(e.target.value)}
              inputMode="url" autoCapitalize="none" autoCorrect="off" spellCheck={false}
              className="w-full px-3 py-3 rounded-xl text-sm"
              style={{ background: 'var(--bg-elev)', border: '1px solid var(--border)' }} />
          </Field>
          <Field label="Username">
            <input value={username} onChange={(e) => setUsername(e.target.value)}
              autoCapitalize="none" autoCorrect="off" spellCheck={false} autoComplete="username"
              className="w-full px-3 py-3 rounded-xl text-sm"
              style={{ background: 'var(--bg-elev)', border: '1px solid var(--border)' }} />
          </Field>
          <Field label="Password">
            <input type="password" value={password} onChange={(e) => setPassword(e.target.value)}
              autoComplete="current-password"
              className="w-full px-3 py-3 rounded-xl text-sm"
              style={{ background: 'var(--bg-elev)', border: '1px solid var(--border)' }} />
          </Field>

          {error && (
            <div className="text-sm rounded-xl px-3 py-2" style={{ background: '#3a1620', color: '#ff9fb0' }}>
              {error}
            </div>
          )}

          <button type="submit" disabled={busy || !username || !password}
            className="w-full py-3 rounded-xl font-semibold text-[#0b0f17] disabled:opacity-50 no-tap-highlight"
            style={{ background: 'linear-gradient(135deg, var(--accent), var(--accent-2))' }}>
            {busy ? 'Signing in…' : 'Sign in'}
          </button>
        </form>

        <p className="text-xs text-center mt-6" style={{ color: 'var(--text-dim)' }}>
          Earmark talks only to its own server, which securely proxies your Audiobookshelf. Your session stays on this device.
        </p>
      </div>
    </div>
  )
}

function Field({ label, children }: { label: string; children: React.ReactNode }) {
  return (
    <label className="block">
      <span className="text-xs font-medium ml-1" style={{ color: 'var(--text-dim)' }}>{label}</span>
      <div className="mt-1">{children}</div>
    </label>
  )
}
