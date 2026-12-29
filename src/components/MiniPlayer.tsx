import { usePlayer } from '../player/PlayerContext'
import { coverUrl } from '../lib/api'
import { useHaptic } from '../lib/haptics'
import { Play, Pause, Book } from './icons'
import { useState } from 'react'

export default function MiniPlayer({ onOpen }: { onOpen: () => void }) {
  const p = usePlayer()
  const tap = useHaptic('light')
  const [failed, setFailed] = useState(false)
  if (!p.item) return null
  const m = p.item.media.metadata
  const frac = p.duration > 0 ? Math.min(1, p.position / p.duration) : 0

  return (
    <div className="fixed left-0 right-0 bottom-0 z-30 pb-safe">
      <div className="mx-2 mb-2 rounded-2xl overflow-hidden shadow-2xl"
        style={{ background: 'var(--bg-elev)', border: '1px solid var(--border)' }}>
        <div className="h-0.5" style={{ background: 'var(--bg-elev2)' }}>
          <div className="h-full" style={{ width: `${frac * 100}%`, background: 'var(--accent)' }} />
        </div>
        <div className="flex items-center gap-3 p-2">
          <button onClick={onOpen} className="flex items-center gap-3 flex-1 min-w-0 no-tap-highlight">
            <div className="w-11 h-11 rounded-lg overflow-hidden grid place-items-center shrink-0" style={{ background: 'var(--bg-elev2)' }}>
              {failed ? <Book size={20} className="opacity-40" /> : <img src={coverUrl(p.item.id)} alt="" onError={() => setFailed(true)} className="w-full h-full object-cover" />}
            </div>
            <div className="min-w-0 text-left">
              <p className="text-sm font-medium truncate">{m.title}</p>
              <p className="text-xs truncate" style={{ color: 'var(--text-dim)' }}>
                {p.chapters[p.currentChapter]?.title || m.authorName}
              </p>
            </div>
          </button>
          <button ref={tap} onClick={p.toggle} aria-label={p.playing ? 'Pause' : 'Play'}
            className="w-10 h-10 rounded-full grid place-items-center shrink-0 no-tap-highlight text-[#0b0f17]"
            style={{ background: 'linear-gradient(135deg, var(--accent), var(--accent-2))' }}>
            {p.playing ? <Pause size={20} /> : <Play size={20} className="ml-0.5" />}
          </button>
        </div>
      </div>
    </div>
  )
}
