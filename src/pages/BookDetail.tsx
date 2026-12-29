import { useEffect, useState } from 'react'
import * as api from '../lib/api'
import type { AbsLibraryItem, AbsMediaProgress } from '../lib/types'
import { usePlayer } from '../player/PlayerContext'
import { fmtDuration, fmtTime, pct } from '../lib/format'
import { ChevronLeft, Play, Book } from '../components/icons'

export default function BookDetail({ itemId, onBack, onOpenPlayer }: {
  itemId: string
  onBack: () => void
  onOpenPlayer: () => void
}) {
  const player = usePlayer()
  const [item, setItem] = useState<AbsLibraryItem | null>(null)
  const [progress, setProgress] = useState<AbsMediaProgress | null>(null)
  const [error, setError] = useState<string | null>(null)
  const [coverFailed, setCoverFailed] = useState(false)

  useEffect(() => {
    let dead = false
    ;(async () => {
      try {
        const [it, prog] = await Promise.all([api.getItem(itemId), api.getProgress(itemId).catch(() => null)])
        if (dead) return
        setItem(it)
        setProgress(prog)
      } catch (e) {
        if (!dead) setError(e instanceof Error ? e.message : 'Failed to load book.')
      }
    })()
    return () => { dead = true }
  }, [itemId])

  async function startPlay(fromStart = false) {
    if (!item) return
    await player.open(item, fromStart ? 0 : undefined, true)
    onOpenPlayer()
  }

  if (error) return <Centered><p style={{ color: '#ff9fb0' }}>{error}</p><BackBtn onBack={onBack} /></Centered>
  if (!item) return <Centered><div className="w-8 h-8 rounded-full border-2 border-t-transparent spin" style={{ borderColor: 'var(--accent)', borderTopColor: 'transparent' }} /></Centered>

  const m = item.media.metadata
  const total = item.media.duration ?? 0
  const chapters = item.media.chapters ?? []
  const hasProgress = progress && progress.currentTime > 0 && !progress.isFinished
  const remaining = hasProgress ? total - progress!.currentTime : total

  return (
    <div className="min-h-full pt-safe pb-28">
      <div className="sticky top-0 z-10 px-2 py-2" style={{ background: 'color-mix(in srgb, var(--bg) 80%, transparent)', backdropFilter: 'blur(12px)' }}>
        <button onClick={onBack} className="p-2 rounded-lg no-tap-highlight flex items-center gap-1 text-sm" style={{ color: 'var(--text-dim)' }}>
          <ChevronLeft size={22} /> Library
        </button>
      </div>

      <div className="px-5">
        <div className="flex justify-center mt-2 mb-5">
          <div className="w-48 h-48 rounded-2xl overflow-hidden shadow-2xl grid place-items-center" style={{ background: 'var(--bg-elev)' }}>
            {coverFailed
              ? <Book size={56} className="opacity-40" />
              : <img src={api.coverUrl(item.id)} alt="" onError={() => setCoverFailed(true)} className="w-full h-full object-cover" />}
          </div>
        </div>

        <h1 className="text-xl font-bold text-center leading-tight">{m.title}</h1>
        {m.authorName && <p className="text-center text-sm mt-1" style={{ color: 'var(--text-dim)' }}>{m.authorName}</p>}
        {m.narratorName && <p className="text-center text-xs mt-0.5" style={{ color: 'var(--text-dim)' }}>Narrated by {m.narratorName}</p>}

        <div className="flex items-center justify-center gap-3 mt-2 text-xs" style={{ color: 'var(--text-dim)' }}>
          <span>{fmtDuration(total)}</span>
          {chapters.length > 0 && <><span>·</span><span>{chapters.length} chapters</span></>}
        </div>

        {hasProgress && (
          <div className="mt-4">
            <div className="h-1.5 rounded-full overflow-hidden" style={{ background: 'var(--bg-elev2)' }}>
              <div className="h-full" style={{ width: pct(progress!.progress), background: 'var(--accent)' }} />
            </div>
            <p className="text-xs mt-1.5 text-center" style={{ color: 'var(--text-dim)' }}>
              {fmtDuration(remaining)} left · {pct(progress!.progress)} done
            </p>
          </div>
        )}

        <button onClick={() => startPlay(false)}
          className="w-full mt-5 py-3.5 rounded-xl font-semibold text-[#0b0f17] flex items-center justify-center gap-2 no-tap-highlight active:opacity-80"
          style={{ background: 'linear-gradient(135deg, var(--accent), var(--accent-2))' }}>
          <Play size={20} /> {hasProgress ? `Resume · ${fmtTime(progress!.currentTime)}` : 'Play'}
        </button>
        {hasProgress && (
          <button onClick={() => startPlay(true)} className="w-full mt-2 py-2 text-sm no-tap-highlight" style={{ color: 'var(--text-dim)' }}>
            Start from beginning
          </button>
        )}

        {m.description && (
          <details className="mt-5 group">
            <summary className="text-sm font-semibold cursor-pointer no-tap-highlight list-none flex items-center justify-between">
              About <span className="text-xs" style={{ color: 'var(--text-dim)' }}>tap to expand</span>
            </summary>
            <p className="text-sm mt-2 leading-relaxed whitespace-pre-line" style={{ color: 'var(--text-dim)' }}>{m.description}</p>
          </details>
        )}

        {chapters.length > 0 && (
          <div className="mt-6">
            <h2 className="text-sm font-semibold mb-2">Chapters</h2>
            <div className="rounded-xl overflow-hidden" style={{ background: 'var(--bg-elev)' }}>
              {chapters.map((c, i) => (
                <button key={c.id} onClick={() => startPlay(false).then(() => player.jumpToChapter(i))}
                  className="w-full flex items-center justify-between px-4 py-3 text-left no-tap-highlight active:bg-black/20"
                  style={{ borderTop: i === 0 ? 'none' : '1px solid var(--border)' }}>
                  <span className="text-sm truncate pr-3">{c.title}</span>
                  <span className="text-xs tabular-nums shrink-0" style={{ color: 'var(--text-dim)' }}>{fmtTime(c.start)}</span>
                </button>
              ))}
            </div>
          </div>
        )}
      </div>
    </div>
  )
}

function Centered({ children }: { children: React.ReactNode }) {
  return <div className="min-h-full grid place-items-center gap-4 px-6 text-center">{children}</div>
}
function BackBtn({ onBack }: { onBack: () => void }) {
  return <button onClick={onBack} className="text-sm" style={{ color: 'var(--accent)' }}>Back to library</button>
}
