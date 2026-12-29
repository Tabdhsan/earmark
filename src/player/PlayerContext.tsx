import { createContext, useCallback, useContext, useEffect, useRef, useState, type ReactNode } from 'react'
import {
  buildTracks, locate, toGlobal, totalDuration, chapterIndexAt, type Track
} from '../lib/audio'
import type { AbsChapter, AbsLibraryItem } from '../lib/types'
import { coverUrl, tokenQS, updateProgress, getProgress } from '../lib/api'

export type SleepMode = { kind: 'off' } | { kind: 'timer'; secondsLeft: number } | { kind: 'chapter'; chapterIndex: number }

interface PlayerState {
  item: AbsLibraryItem | null
  tracks: Track[]
  chapters: AbsChapter[]
  position: number // global seconds
  duration: number // total book seconds
  playing: boolean
  rate: number
  skipBack: number
  skipFwd: number
  currentChapter: number
  loading: boolean
  error: string | null
  sleep: SleepMode
  ready: boolean // a book is loaded
}

interface PlayerApi extends PlayerState {
  open: (item: AbsLibraryItem, startAt?: number, autoplay?: boolean) => Promise<void>
  toggle: () => void
  play: () => void
  pause: () => void
  seekTo: (global: number) => void
  skip: (delta: number) => void
  nextChapter: () => void
  prevChapter: () => void
  jumpToChapter: (i: number) => void
  setRate: (r: number) => void
  setSkip: (back: number, fwd: number) => void
  setSleep: (mode: SleepMode) => void
  close: () => void
}

const Ctx = createContext<PlayerApi | null>(null)
export function usePlayer() {
  const v = useContext(Ctx)
  if (!v) throw new Error('usePlayer must be used within PlayerProvider')
  return v
}

const SKIP_BACK_KEY = 'earmark.skipBack'
const SKIP_FWD_KEY = 'earmark.skipFwd'
const rateKey = (id: string) => `earmark.rate.${id}`

function readNum(key: string, fallback: number): number {
  try { const v = localStorage.getItem(key); return v ? Number(v) : fallback } catch { return fallback }
}

export function PlayerProvider({ children }: { children: ReactNode }) {
  const audioRef = useRef<HTMLAudioElement | null>(null)
  if (audioRef.current === null && typeof Audio !== 'undefined') {
    audioRef.current = new Audio()
    audioRef.current.preload = 'auto'
  }

  // Engine refs (avoid stale closures inside event handlers)
  const tracksRef = useRef<Track[]>([])
  const curRef = useRef(0)
  const loadedIdxRef = useRef(-1)
  const pendingSeekRef = useRef<number | null>(null)
  const itemRef = useRef<AbsLibraryItem | null>(null)
  const chaptersRef = useRef<AbsChapter[]>([])
  const rateRef = useRef(1)
  const sleepRef = useRef<SleepMode>({ kind: 'off' })

  const [state, setState] = useState<PlayerState>({
    item: null, tracks: [], chapters: [], position: 0, duration: 0,
    playing: false, rate: 1,
    skipBack: readNum(SKIP_BACK_KEY, 15), skipFwd: readNum(SKIP_FWD_KEY, 30),
    currentChapter: -1, loading: false, error: null, sleep: { kind: 'off' }, ready: false
  })
  const patch = (p: Partial<PlayerState>) => setState((s) => ({ ...s, ...p }))

  // ---- progress persistence -------------------------------------------------
  const lastSaveRef = useRef(0)
  const saveProgress = useCallback((force = false) => {
    const item = itemRef.current
    const tracks = tracksRef.current
    if (!item || tracks.length === 0) return
    const audio = audioRef.current!
    const global = toGlobal(tracks, curRef.current, audio.currentTime)
    const total = totalDuration(tracks)
    const now = Date.now()
    if (!force && now - lastSaveRef.current < 9000) return
    lastSaveRef.current = now
    const isFinished = total > 0 && global >= total - 5
    updateProgress(item.id, { currentTime: global, duration: total, isFinished }).catch(() => {})
  }, [])

  // ---- media session --------------------------------------------------------
  const updateMediaSession = useCallback((chapterIdx: number) => {
    if (!('mediaSession' in navigator)) return
    const item = itemRef.current
    if (!item) return
    const md = item.media.metadata
    const chapterTitle = chaptersRef.current[chapterIdx]?.title
    try {
      navigator.mediaSession.metadata = new MediaMetadata({
        title: md.title || 'Audiobook',
        artist: md.authorName || '',
        album: chapterTitle || md.title || '',
        artwork: [
          { src: coverUrl(item.id), sizes: '512x512', type: 'image/jpeg' }
        ]
      })
    } catch { /* ignore */ }
  }, [])

  // ---- core: load a track into the element ----------------------------------
  const applyTrack = useCallback((trackIndex: number, localTime: number, autoplay: boolean) => {
    const audio = audioRef.current!
    const t = tracksRef.current[trackIndex]
    if (!t) return
    curRef.current = trackIndex
    if (loadedIdxRef.current !== trackIndex) {
      loadedIdxRef.current = trackIndex
      pendingSeekRef.current = localTime
      audio.src = t.url
      audio.load()
    } else {
      audio.currentTime = localTime
      pendingSeekRef.current = null
    }
    if (autoplay) audio.play().catch(() => {})
  }, [])

  /** Live global position read straight from the element (never stale). */
  const liveGlobal = useCallback(() => {
    const tracks = tracksRef.current
    if (tracks.length === 0) return 0
    return toGlobal(tracks, curRef.current, audioRef.current?.currentTime ?? 0)
  }, [])

  // ---- attach element listeners once ----------------------------------------
  useEffect(() => {
    const audio = audioRef.current
    if (!audio) return

    const onLoaded = () => {
      audio.playbackRate = rateRef.current
      if (pendingSeekRef.current != null) {
        try { audio.currentTime = pendingSeekRef.current } catch { /* ignore */ }
        pendingSeekRef.current = null
      }
    }
    const onTime = () => {
      const tracks = tracksRef.current
      if (tracks.length === 0) return
      const global = toGlobal(tracks, curRef.current, audio.currentTime)
      const ch = chapterIndexAt(chaptersRef.current, global)
      setState((s) => {
        if (s.currentChapter !== ch) updateMediaSession(ch)
        return { ...s, position: global, currentChapter: ch }
      })
      // end-of-chapter sleep check
      const sm = sleepRef.current
      if (sm.kind === 'chapter' && ch > sm.chapterIndex) {
        audio.pause()
        sleepRef.current = { kind: 'off' }
        patch({ sleep: { kind: 'off' } })
      }
      saveProgress(false)
      if ('mediaSession' in navigator && isFinite(audio.duration)) {
        try {
          navigator.mediaSession.setPositionState({
            duration: totalDuration(tracks),
            position: Math.min(global, totalDuration(tracks)),
            playbackRate: audio.playbackRate
          })
        } catch { /* ignore */ }
      }
    }
    const onEnded = () => {
      const tracks = tracksRef.current
      if (curRef.current < tracks.length - 1) {
        applyTrack(curRef.current + 1, 0, true) // seamless next file
      } else {
        patch({ playing: false })
        saveProgress(true)
      }
    }
    const onPlay = () => { patch({ playing: true }); if ('mediaSession' in navigator) navigator.mediaSession.playbackState = 'playing' }
    const onPause = () => { patch({ playing: false }); if ('mediaSession' in navigator) navigator.mediaSession.playbackState = 'paused'; saveProgress(true) }
    const onError = () => { patch({ error: 'Playback error — the audio file could not be loaded.' }) }

    audio.addEventListener('loadedmetadata', onLoaded)
    audio.addEventListener('canplay', onLoaded)
    audio.addEventListener('timeupdate', onTime)
    audio.addEventListener('ended', onEnded)
    audio.addEventListener('play', onPlay)
    audio.addEventListener('pause', onPause)
    audio.addEventListener('error', onError)
    return () => {
      audio.removeEventListener('loadedmetadata', onLoaded)
      audio.removeEventListener('canplay', onLoaded)
      audio.removeEventListener('timeupdate', onTime)
      audio.removeEventListener('ended', onEnded)
      audio.removeEventListener('play', onPlay)
      audio.removeEventListener('pause', onPause)
      audio.removeEventListener('error', onError)
    }
  }, [applyTrack, saveProgress, updateMediaSession])

  // ---- sleep timer countdown ------------------------------------------------
  useEffect(() => {
    const id = setInterval(() => {
      const sm = sleepRef.current
      if (sm.kind !== 'timer') return
      const left = sm.secondsLeft - 1
      if (left <= 0) {
        audioRef.current?.pause()
        sleepRef.current = { kind: 'off' }
        patch({ sleep: { kind: 'off' } })
      } else {
        sleepRef.current = { kind: 'timer', secondsLeft: left }
        patch({ sleep: { kind: 'timer', secondsLeft: left } })
      }
    }, 1000)
    return () => clearInterval(id)
  }, [])

  // ---- save on page hide / unload ------------------------------------------
  useEffect(() => {
    const onHide = () => saveProgress(true)
    document.addEventListener('visibilitychange', () => { if (document.hidden) saveProgress(true) })
    window.addEventListener('pagehide', onHide)
    window.addEventListener('beforeunload', onHide)
    return () => {
      window.removeEventListener('pagehide', onHide)
      window.removeEventListener('beforeunload', onHide)
    }
  }, [saveProgress])

  // ---- media session action handlers ---------------------------------------
  useEffect(() => {
    if (!('mediaSession' in navigator)) return
    const ms = navigator.mediaSession
    const handlers: [MediaSessionAction, MediaSessionActionHandler][] = [
      ['play', () => api.play()],
      ['pause', () => api.pause()],
      ['seekbackward', () => api.skip(-state.skipBack)],
      ['seekforward', () => api.skip(state.skipFwd)],
      ['previoustrack', () => api.prevChapter()],
      ['nexttrack', () => api.nextChapter()],
      ['seekto', (d) => { if (d.seekTime != null) api.seekTo(d.seekTime) }]
    ]
    for (const [a, h] of handlers) { try { ms.setActionHandler(a, h) } catch { /* ignore */ } }
    return () => { for (const [a] of handlers) { try { ms.setActionHandler(a, null) } catch { /* ignore */ } } }
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [state.skipBack, state.skipFwd])

  // ---- public API -----------------------------------------------------------
  const api: PlayerApi = {
    ...state,
    open: async (item, startAt, autoplay = true) => {
      patch({ loading: true, error: null })
      try {
        const audioFiles = item.media.audioFiles || []
        if (audioFiles.length === 0) throw new Error('This book has no audio files.')
        const tracks = buildTracks(item.id, audioFiles, tokenQS())
        const chapters = item.media.chapters || []
        const total = totalDuration(tracks)
        tracksRef.current = tracks
        chaptersRef.current = chapters
        itemRef.current = item
        loadedIdxRef.current = -1 // force fresh <audio> src for the new book
        rateRef.current = readNum(rateKey(item.id), 1)

        let start = startAt ?? 0
        if (startAt == null) {
          const prog = await getProgress(item.id).catch(() => null)
          if (prog && !prog.isFinished) start = prog.currentTime
        }
        const loc = locate(tracks, start)
        patch({
          item, tracks, chapters, duration: total, position: start,
          rate: rateRef.current, currentChapter: chapterIndexAt(chapters, start),
          loading: false, ready: true, playing: false
        })
        updateMediaSession(chapterIndexAt(chapters, start))
        applyTrack(loc.trackIndex, loc.localTime, autoplay)
      } catch (e) {
        patch({ loading: false, error: e instanceof Error ? e.message : 'Failed to load book.' })
      }
    },
    play: () => { audioRef.current?.play().catch(() => {}) },
    pause: () => { audioRef.current?.pause() },
    toggle: () => { const a = audioRef.current!; if (a.paused) a.play().catch(() => {}); else a.pause() },
    seekTo: (global) => {
      const tracks = tracksRef.current
      const loc = locate(tracks, global)
      const audio = audioRef.current!
      if (loc.trackIndex === curRef.current) {
        audio.currentTime = loc.localTime
      } else {
        applyTrack(loc.trackIndex, loc.localTime, !audio.paused)
      }
      patch({ position: Math.max(0, Math.min(global, totalDuration(tracks))) })
    },
    skip: (delta) => { api.seekTo(liveGlobal() + delta) },
    nextChapter: () => {
      const ch = chaptersRef.current
      const i = chapterIndexAt(ch, liveGlobal())
      if (i >= 0 && i < ch.length - 1) api.seekTo(ch[i + 1].start)
    },
    prevChapter: () => {
      const ch = chaptersRef.current
      const pos = liveGlobal()
      const i = chapterIndexAt(ch, pos)
      // if >3s into current chapter, go to its start; else previous chapter
      if (i >= 0) {
        const intoChapter = pos - ch[i].start
        if (intoChapter > 3 || i === 0) api.seekTo(ch[i].start)
        else api.seekTo(ch[i - 1].start)
      }
    },
    jumpToChapter: (i) => { const c = chaptersRef.current[i]; if (c) api.seekTo(c.start) },
    setRate: (r) => {
      rateRef.current = r
      if (audioRef.current) audioRef.current.playbackRate = r
      const item = itemRef.current
      if (item) { try { localStorage.setItem(rateKey(item.id), String(r)) } catch { /* ignore */ } }
      patch({ rate: r })
    },
    setSkip: (back, fwd) => {
      try { localStorage.setItem(SKIP_BACK_KEY, String(back)); localStorage.setItem(SKIP_FWD_KEY, String(fwd)) } catch { /* ignore */ }
      patch({ skipBack: back, skipFwd: fwd })
    },
    setSleep: (mode) => {
      if (mode.kind === 'chapter') {
        const i = chapterIndexAt(chaptersRef.current, state.position)
        mode = { kind: 'chapter', chapterIndex: Math.max(0, i) }
      }
      sleepRef.current = mode
      patch({ sleep: mode })
    },
    close: () => {
      saveProgress(true)
      audioRef.current?.pause()
      if (audioRef.current) audioRef.current.removeAttribute('src')
      tracksRef.current = []
      itemRef.current = null
      loadedIdxRef.current = -1
      patch({ item: null, tracks: [], chapters: [], ready: false, playing: false, position: 0, duration: 0 })
    }
  }

  return <Ctx.Provider value={api}>{children}</Ctx.Provider>
}
