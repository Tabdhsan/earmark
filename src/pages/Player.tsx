import { useMemo, useRef, useState } from 'react'
import { usePlayer } from '../player/PlayerContext'
import { chapterTicks } from '../lib/audio'
import { coverUrl, createBookmark } from '../lib/api'
import { fmtTime, fmtDuration } from '../lib/format'
import { useHaptic } from '../lib/haptics'
import {
  ChevronDown, Play, Pause, Back, Fwd, PrevCh, NextCh,
  ListIcon, Moon, Gauge, Book, Bookmark, SpeechBubble
} from '../components/icons'

type Sheet = null | 'chapters' | 'speed' | 'sleep' | 'skip'

export default function Player({ onClose, onFeedback, variant = 'overlay' }: {
  onClose?: () => void
  onFeedback: () => void
  variant?: 'overlay' | 'pane'
}) {
  const p = usePlayer()
  const isPane = variant === 'pane'
  const tap = useHaptic('light')
  const [sheet, setSheet] = useState<Sheet>(null)
  const [scrub, setScrub] = useState<number | null>(null)
  const [coverFailed, setCoverFailed] = useState(false)
  const [toast, setToast] = useState<string | null>(null)

  const pos = scrub ?? p.position
  const total = p.duration || 1
  const ticks = useMemo(() => chapterTicks(p.chapters, total), [p.chapters, total])
  const chapterTitle = p.chapters[p.currentChapter]?.title
  const m = p.item?.media.metadata

  function showToast(t: string) { setToast(t); setTimeout(() => setToast(null), 1800) }

  async function bookmark() {
    if (!p.item) return
    try {
      await createBookmark(p.item.id, p.position, chapterTitle || fmtTime(p.position))
      showToast('Bookmark saved')
    } catch { showToast('Could not save bookmark') }
  }

  if (!p.item) return null

  return (
    <div className={`flex flex-col pb-safe ${isPane ? 'h-full pt-safe' : 'fixed inset-0 z-40 pt-safe'}`}
      style={{ background: 'radial-gradient(120% 80% at 50% 0%, #1a2334 0%, var(--bg) 60%)' }}>
      {/* header */}
      <div className="flex items-center justify-between px-4 py-3">
        {isPane ? (
          <span className="w-[68px]" aria-hidden />
        ) : (
          <button onClick={onClose} className="p-1.5 w-[68px] no-tap-highlight" style={{ color: 'var(--text-dim)' }} aria-label="Close player">
            <ChevronDown size={26} />
          </button>
        )}
        <p className="text-xs font-medium uppercase tracking-wide truncate min-w-0 flex-1 px-2 text-center" style={{ color: 'var(--text-dim)' }}>
          {m?.title}
        </p>
        <div className="flex items-center">
          <button ref={tap} onClick={onFeedback} className="p-1.5 no-tap-highlight" style={{ color: 'var(--text-dim)' }} aria-label="Send feedback">
            <SpeechBubble size={22} />
          </button>
          <button onClick={bookmark} className="p-1.5 no-tap-highlight" style={{ color: 'var(--text-dim)' }} aria-label="Bookmark">
            <Bookmark size={22} />
          </button>
        </div>
      </div>

      {/* cover */}
      <div className="flex-1 flex items-center justify-center px-8 min-h-0">
        <div className="w-full max-w-[280px] aspect-square rounded-2xl overflow-hidden shadow-2xl grid place-items-center"
          style={{ background: 'var(--bg-elev)' }}>
          {coverFailed
            ? <Book size={72} className="opacity-40" />
            : <img src={coverUrl(p.item.id)} alt="" onError={() => setCoverFailed(true)} className="w-full h-full object-cover" />}
        </div>
      </div>

      {/* meta */}
      <div className="px-6 text-center">
        <h2 className="text-lg font-bold leading-tight truncate">{m?.title}</h2>
        <p className="text-sm truncate" style={{ color: 'var(--text-dim)' }}>{m?.authorName}</p>
        <button onClick={() => setSheet('chapters')} className="mt-1 text-sm font-medium truncate max-w-full no-tap-highlight" style={{ color: 'var(--accent)' }}>
          {chapterTitle || 'No chapters'}
        </button>
      </div>

      {/* scrubber */}
      <div className="px-6 mt-3">
        <Scrubber
          pos={pos} total={total} ticks={ticks}
          onScrub={(v) => setScrub(v)}
          onCommit={(v) => { setScrub(null); p.seekTo(v) }}
        />
        <div className="flex justify-between text-xs tabular-nums mt-1" style={{ color: 'var(--text-dim)' }}>
          <span>{fmtTime(pos)}</span>
          <span>-{fmtTime(Math.max(0, total - pos))}</span>
        </div>
      </div>

      {/* transport */}
      <div className="px-6 mt-2 flex items-center justify-between">
        <button ref={tap} onClick={p.prevChapter} className="p-2 no-tap-highlight" aria-label="Previous chapter"><PrevCh size={24} /></button>
        <button ref={tap} onClick={() => p.skip(-p.skipBack)} className="p-2 no-tap-highlight" aria-label="Skip back"><Back size={34} label={String(p.skipBack)} /></button>
        <button ref={tap} onClick={p.toggle}
          className="w-[72px] h-[72px] rounded-full grid place-items-center text-[#0b0f17] shadow-xl no-tap-highlight active:scale-95 transition-transform"
          style={{ background: 'linear-gradient(135deg, var(--accent), var(--accent-2))' }}
          aria-label={p.playing ? 'Pause' : 'Play'}>
          {p.playing ? <Pause size={34} /> : <Play size={34} className="ml-0.5" />}
        </button>
        <button ref={tap} onClick={() => p.skip(p.skipFwd)} className="p-2 no-tap-highlight" aria-label="Skip forward"><Fwd size={34} label={String(p.skipFwd)} /></button>
        <button ref={tap} onClick={p.nextChapter} className="p-2 no-tap-highlight" aria-label="Next chapter"><NextCh size={24} /></button>
      </div>

      {/* bottom tools */}
      <div className="px-4 mt-4 flex items-center justify-around">
        <Tool icon={<Gauge size={20} />} label={`${p.rate}x`} onClick={() => setSheet('speed')} />
        <Tool icon={<Moon size={20} />} label={sleepLabel(p.sleep)} active={p.sleep.kind !== 'off'} onClick={() => setSheet('sleep')} />
        <Tool icon={<Back size={20} label="" />} label="Skip" onClick={() => setSheet('skip')} />
        <Tool icon={<ListIcon size={20} />} label="Chapters" onClick={() => setSheet('chapters')} />
      </div>

      {p.error && <p className="text-center text-xs mt-2 px-6" style={{ color: '#ff9fb0' }}>{p.error}</p>}

      {toast && (
        <div className="absolute left-1/2 -translate-x-1/2 bottom-24 px-4 py-2 rounded-full text-sm shadow-lg"
          style={{ background: 'var(--bg-elev2)' }}>{toast}</div>
      )}

      {sheet === 'chapters' && <ChaptersSheet onClose={() => setSheet(null)} />}
      {sheet === 'speed' && <SpeedSheet onClose={() => setSheet(null)} />}
      {sheet === 'sleep' && <SleepSheet onClose={() => setSheet(null)} />}
      {sheet === 'skip' && <SkipSheet onClose={() => setSheet(null)} />}
    </div>
  )
}

function Tool({ icon, label, onClick, active }: { icon: React.ReactNode; label: string; onClick: () => void; active?: boolean }) {
  return (
    <button onClick={onClick} className="flex flex-col items-center gap-1 px-3 py-1.5 rounded-xl no-tap-highlight"
      style={{ color: active ? 'var(--accent)' : 'var(--text-dim)' }}>
      {icon}
      <span className="text-[11px] font-medium">{label}</span>
    </button>
  )
}

function Scrubber({ pos, total, ticks, onScrub, onCommit }: {
  pos: number; total: number; ticks: number[]
  onScrub: (v: number) => void; onCommit: (v: number) => void
}) {
  const vRef = useRef(pos)
  vRef.current = pos
  const fill = `${(pos / total) * 100}%`
  return (
    <div className="relative">
      {/* chapter ticks */}
      <div className="absolute inset-x-0 top-1/2 -translate-y-1/2 h-1.5 pointer-events-none">
        {ticks.map((f, i) => (
          <div key={i} className="absolute w-[2px] h-1.5 rounded"
            style={{ left: `calc(${f * 100}% - 1px)`, background: 'color-mix(in srgb, var(--text) 45%, transparent)' }} />
        ))}
      </div>
      <input type="range" className="scrubber relative" min={0} max={total} step={1} value={Math.min(pos, total)}
        style={{ ['--fill' as string]: fill }}
        onChange={(e) => { const v = Number(e.target.value); vRef.current = v; onScrub(v) }}
        onPointerUp={() => onCommit(vRef.current)}
        onMouseUp={() => onCommit(vRef.current)}
        onTouchEnd={() => onCommit(vRef.current)}
        onKeyUp={() => onCommit(vRef.current)}
      />
    </div>
  )
}

function Sheet({ title, onClose, children }: { title: string; onClose: () => void; children: React.ReactNode }) {
  return (
    <div className="fixed inset-0 z-50 flex items-end" onClick={onClose}>
      <div className="absolute inset-0" style={{ background: 'rgba(0,0,0,0.5)' }} />
      <div className="relative w-full rounded-t-3xl max-h-[70vh] flex flex-col pb-safe"
        style={{ background: 'var(--bg-elev)' }} onClick={(e) => e.stopPropagation()}>
        <div className="flex items-center justify-between px-5 pt-4 pb-2">
          <h3 className="font-semibold">{title}</h3>
          <button onClick={onClose} className="text-sm no-tap-highlight" style={{ color: 'var(--accent)' }}>Done</button>
        </div>
        <div className="overflow-y-auto px-2 pb-4">{children}</div>
      </div>
    </div>
  )
}

function ChaptersSheet({ onClose }: { onClose: () => void }) {
  const p = usePlayer()
  const tap = useHaptic('light')
  return (
    <Sheet title="Chapters" onClose={onClose}>
      {p.chapters.map((c, i) => {
        const active = i === p.currentChapter
        const len = (c.end || (p.chapters[i + 1]?.start ?? p.duration)) - c.start
        return (
          <button key={c.id} ref={tap} onClick={() => { p.jumpToChapter(i); onClose() }}
            className="w-full flex items-center justify-between px-3 py-2.5 rounded-xl text-left no-tap-highlight active:bg-black/20"
            style={{ background: active ? 'color-mix(in srgb, var(--accent) 18%, transparent)' : 'transparent' }}>
            <span className="truncate pr-3 text-sm" style={{ color: active ? 'var(--accent)' : 'var(--text)' }}>{c.title}</span>
            <span className="text-xs tabular-nums shrink-0" style={{ color: 'var(--text-dim)' }}>{fmtDuration(len)}</span>
          </button>
        )
      })}
    </Sheet>
  )
}

function SpeedSheet({ onClose }: { onClose: () => void }) {
  const p = usePlayer()
  const tap = useHaptic('light')
  const presets = [0.75, 1, 1.25, 1.5, 1.75, 2, 2.5, 3]
  const dec = () => p.setRate(Math.max(0.5, +(p.rate - 0.1).toFixed(2)))
  const inc = () => p.setRate(Math.min(3, +(p.rate + 0.1).toFixed(2)))
  return (
    <Sheet title="Playback speed" onClose={onClose}>
      <div className="flex items-center justify-center gap-6 py-3">
        <button ref={tap} onClick={dec} className="w-11 h-11 rounded-full text-2xl grid place-items-center no-tap-highlight" style={{ background: 'var(--bg-elev2)' }}>−</button>
        <span className="text-3xl font-bold tabular-nums w-24 text-center">{p.rate.toFixed(2)}x</span>
        <button ref={tap} onClick={inc} className="w-11 h-11 rounded-full text-2xl grid place-items-center no-tap-highlight" style={{ background: 'var(--bg-elev2)' }}>+</button>
      </div>
      <div className="grid grid-cols-4 gap-2 px-2">
        {presets.map((s) => (
          <button key={s} ref={tap} onClick={() => p.setRate(s)}
            className="py-2 rounded-lg text-sm font-medium no-tap-highlight"
            style={{ background: Math.abs(p.rate - s) < 0.001 ? 'var(--accent)' : 'var(--bg-elev2)', color: Math.abs(p.rate - s) < 0.001 ? '#0b0f17' : 'var(--text)' }}>
            {s}x
          </button>
        ))}
      </div>
      <p className="text-xs text-center mt-3" style={{ color: 'var(--text-dim)' }}>Remembered per book</p>
    </Sheet>
  )
}

function SkipSheet({ onClose }: { onClose: () => void }) {
  const p = usePlayer()
  const opts = [10, 15, 30]
  return (
    <Sheet title="Skip intervals" onClose={onClose}>
      <div className="px-2 py-1 space-y-4">
        <div>
          <p className="text-xs mb-1.5 ml-1" style={{ color: 'var(--text-dim)' }}>Skip back</p>
          <div className="grid grid-cols-3 gap-2">
            {opts.map((s) => (
              <button key={s} onClick={() => p.setSkip(s, p.skipFwd)}
                className="py-2.5 rounded-lg text-sm font-medium no-tap-highlight"
                style={{ background: p.skipBack === s ? 'var(--accent)' : 'var(--bg-elev2)', color: p.skipBack === s ? '#0b0f17' : 'var(--text)' }}>
                {s}s
              </button>
            ))}
          </div>
        </div>
        <div>
          <p className="text-xs mb-1.5 ml-1" style={{ color: 'var(--text-dim)' }}>Skip forward</p>
          <div className="grid grid-cols-3 gap-2">
            {opts.map((s) => (
              <button key={s} onClick={() => p.setSkip(p.skipBack, s)}
                className="py-2.5 rounded-lg text-sm font-medium no-tap-highlight"
                style={{ background: p.skipFwd === s ? 'var(--accent)' : 'var(--bg-elev2)', color: p.skipFwd === s ? '#0b0f17' : 'var(--text)' }}>
                {s}s
              </button>
            ))}
          </div>
        </div>
      </div>
    </Sheet>
  )
}

function SleepSheet({ onClose }: { onClose: () => void }) {
  const p = usePlayer()
  const mins = [5, 10, 15, 30, 45, 60]
  return (
    <Sheet title="Sleep timer" onClose={onClose}>
      <div className="grid grid-cols-3 gap-2 px-2">
        <SleepBtn label="Off" active={p.sleep.kind === 'off'} onClick={() => { p.setSleep({ kind: 'off' }); onClose() }} />
        {mins.map((mm) => (
          <SleepBtn key={mm} label={`${mm} min`}
            active={p.sleep.kind === 'timer' && Math.ceil(p.sleep.secondsLeft / 60) === mm}
            onClick={() => { p.setSleep({ kind: 'timer', secondsLeft: mm * 60 }); onClose() }} />
        ))}
        <div className="col-span-3">
          <SleepBtn label="End of chapter" wide active={p.sleep.kind === 'chapter'}
            onClick={() => { p.setSleep({ kind: 'chapter', chapterIndex: p.currentChapter }); onClose() }} />
        </div>
      </div>
      {p.sleep.kind === 'timer' && (
        <p className="text-sm text-center mt-3 tabular-nums" style={{ color: 'var(--accent)' }}>{fmtTime(p.sleep.secondsLeft)} remaining</p>
      )}
    </Sheet>
  )
}

function SleepBtn({ label, active, onClick, wide }: { label: string; active: boolean; onClick: () => void; wide?: boolean }) {
  const tap = useHaptic('light')
  return (
    <button ref={tap} onClick={onClick}
      className={`py-3 rounded-xl text-sm font-medium no-tap-highlight ${wide ? 'w-full' : ''}`}
      style={{ background: active ? 'var(--accent)' : 'var(--bg-elev2)', color: active ? '#0b0f17' : 'var(--text)' }}>
      {label}
    </button>
  )
}

function sleepLabel(s: ReturnType<typeof usePlayer>['sleep']): string {
  if (s.kind === 'off') return 'Sleep'
  if (s.kind === 'chapter') return 'End ch.'
  return fmtTime(s.secondsLeft)
}
