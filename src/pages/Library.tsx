import { useEffect, useState } from 'react'
import * as api from '../lib/api'
import type { AbsLibrary, AbsLibraryItem, AbsMediaProgress } from '../lib/types'
import { useAuth } from '../auth/AuthContext'
import { pct } from '../lib/format'
import { useHaptic } from '../lib/haptics'
import { LogOut, Book, SpeechBubble } from '../components/icons'

export default function Library({ onOpenBook, onFeedback }: {
  onOpenBook: (id: string) => void
  onFeedback: () => void
}) {
  const { user, logout } = useAuth()
  const tap = useHaptic('light')
  const [libraries, setLibraries] = useState<AbsLibrary[]>([])
  const [libId, setLibId] = useState<string | null>(null)
  const [items, setItems] = useState<AbsLibraryItem[]>([])
  const [progress, setProgress] = useState<Record<string, AbsMediaProgress>>({})
  const [loading, setLoading] = useState(true)
  const [error, setError] = useState<string | null>(null)

  useEffect(() => {
    let dead = false
    ;(async () => {
      try {
        const libs = (await api.getLibraries()).filter((l) => l.mediaType === 'book')
        if (dead) return
        setLibraries(libs)
        const first = libs[0]?.id ?? null
        setLibId(first)
      } catch (e) {
        if (!dead) setError(e instanceof Error ? e.message : 'Failed to load libraries.')
      }
    })()
    return () => { dead = true }
  }, [])

  useEffect(() => {
    if (!libId) return
    let dead = false
    setLoading(true)
    ;(async () => {
      try {
        const [its, prog] = await Promise.all([api.getLibraryItems(libId), api.getProgressMap()])
        if (dead) return
        setItems(its)
        setProgress(prog)
      } catch (e) {
        if (!dead) setError(e instanceof Error ? e.message : 'Failed to load books.')
      } finally {
        if (!dead) setLoading(false)
      }
    })()
    return () => { dead = true }
  }, [libId])

  return (
    <div className="min-h-full pt-safe pb-28 px-safe">
     <div className="content-shell">
      <header className="sticky top-0 z-10 px-4 pt-3 pb-3 flex items-center justify-between"
        style={{ background: 'color-mix(in srgb, var(--bg) 85%, transparent)', backdropFilter: 'blur(12px)' }}>
        <div>
          <h1 className="text-xl font-bold tracking-tight">Library</h1>
          <p className="text-xs" style={{ color: 'var(--text-dim)' }}>
            {user?.username ? `${user.username} · ` : ''}{items.length} book{items.length === 1 ? '' : 's'}
          </p>
        </div>
        <div className="flex items-center gap-1">
          <button ref={tap} onClick={onFeedback} aria-label="Send feedback"
            className="p-2 rounded-lg no-tap-highlight" style={{ color: 'var(--text-dim)' }}>
            <SpeechBubble size={20} />
          </button>
          <button onClick={logout} aria-label="Sign out"
            className="p-2 rounded-lg no-tap-highlight" style={{ color: 'var(--text-dim)' }}>
            <LogOut size={20} />
          </button>
        </div>
      </header>

      {libraries.length > 1 && (
        <div className="px-4 pb-2 flex gap-2 overflow-x-auto">
          {libraries.map((l) => (
            <button key={l.id} onClick={() => setLibId(l.id)}
              className="px-3 py-1.5 rounded-full text-sm whitespace-nowrap no-tap-highlight"
              style={{ background: l.id === libId ? 'var(--accent)' : 'var(--bg-elev)', color: l.id === libId ? '#0b0f17' : 'var(--text)' }}>
              {l.name}
            </button>
          ))}
        </div>
      )}

      {error && <p className="px-4 py-6 text-sm" style={{ color: '#ff9fb0' }}>{error}</p>}
      {loading && <Grid.Skeleton />}

      {!loading && !error && (
        <div className="lib-grid gap-4 px-4 pt-2">
          {items.map((it) => {
            const p = progress[it.id]
            return (
              <button key={it.id} onClick={() => onOpenBook(it.id)}
                className="text-left no-tap-highlight active:opacity-70 transition-opacity">
                <Cover item={it} />
                <div className="mt-2">
                  <p className="text-sm font-medium leading-tight line-clamp-2">{it.media.metadata.title}</p>
                  <p className="text-xs line-clamp-1" style={{ color: 'var(--text-dim)' }}>{it.media.metadata.authorName}</p>
                </div>
                {p && p.progress > 0 && !p.isFinished && (
                  <div className="mt-1.5 h-1 rounded-full overflow-hidden" style={{ background: 'var(--bg-elev2)' }}>
                    <div className="h-full" style={{ width: pct(p.progress), background: 'var(--accent)' }} />
                  </div>
                )}
                {p?.isFinished && (
                  <p className="mt-1 text-[11px] font-medium" style={{ color: 'var(--accent)' }}>Finished</p>
                )}
              </button>
            )
          })}
        </div>
      )}
     </div>
    </div>
  )
}

function Cover({ item }: { item: AbsLibraryItem }) {
  const [failed, setFailed] = useState(false)
  return (
    <div className="aspect-square rounded-xl overflow-hidden grid place-items-center shadow-lg"
      style={{ background: 'var(--bg-elev)' }}>
      {failed ? (
        <Book size={40} className="opacity-40" />
      ) : (
        <img src={api.coverUrl(item.id)} alt="" loading="lazy" onError={() => setFailed(true)}
          className="w-full h-full object-cover" />
      )}
    </div>
  )
}

const Grid = {
  Skeleton() {
    return (
      <div className="lib-grid gap-4 px-4 pt-2 content-shell">
        {Array.from({ length: 12 }).map((_, i) => (
          <div key={i}>
            <div className="aspect-square rounded-xl animate-pulse" style={{ background: 'var(--bg-elev)' }} />
            <div className="h-3 mt-2 rounded animate-pulse w-3/4" style={{ background: 'var(--bg-elev)' }} />
          </div>
        ))}
      </div>
    )
  }
}
