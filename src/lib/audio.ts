// Pure player-math core: map a global book position across many audio files.
// A book in Audiobookshelf is N audio files played back-to-back. The <audio>
// element can only hold one file at a time, so we track a GLOBAL position and
// translate it to (track, local time within that track) and back.
//
// These functions are deliberately dependency-free and unit-tested.

import type { AbsAudioFile, AbsChapter } from './types'

export interface Track {
  index: number // ABS audioFile.index (keeps original ordering)
  ino: string
  startOffset: number // global seconds where this track begins
  duration: number
  title: string
  url: string // stream path relative to our origin
}

export interface Located {
  trackIndex: number // position in the tracks array (0-based)
  localTime: number // seconds within that track
}

/**
 * Build the ordered track list with cumulative global start offsets.
 * contentUrl matches ABS: /api/items/:id/file/:ino
 */
export function buildTracks(itemId: string, audioFiles: AbsAudioFile[], tokenQS = ''): Track[] {
  const ordered = [...audioFiles].sort((a, b) => a.index - b.index)
  let offset = 0
  return ordered.map((f) => {
    const t: Track = {
      index: f.index,
      ino: f.ino,
      startOffset: offset,
      duration: f.duration,
      title: f.metadata?.filename ?? `Track ${f.index}`,
      url: `/api/items/${itemId}/file/${f.ino}${tokenQS}`
    }
    offset += f.duration
    return t
  })
}

/** Sum of all track durations = full book length in seconds. */
export function totalDuration(tracks: Track[]): number {
  return tracks.reduce((s, t) => s + t.duration, 0)
}

/**
 * Given a global time, find which track contains it and the local offset.
 * Clamps to [0, totalDuration]. Returns the last track for the exact end.
 */
export function locate(tracks: Track[], globalTime: number): Located {
  if (tracks.length === 0) return { trackIndex: 0, localTime: 0 }
  const total = totalDuration(tracks)
  const g = Math.max(0, Math.min(globalTime, total))
  for (let i = 0; i < tracks.length; i++) {
    const t = tracks[i]
    const end = t.startOffset + t.duration
    // last track is inclusive of its end so the very end resolves here
    if (g < end || i === tracks.length - 1) {
      return { trackIndex: i, localTime: Math.max(0, g - t.startOffset) }
    }
  }
  return { trackIndex: tracks.length - 1, localTime: tracks[tracks.length - 1].duration }
}

/** Inverse of locate: (track, local) -> global seconds. */
export function toGlobal(tracks: Track[], trackIndex: number, localTime: number): number {
  const t = tracks[trackIndex]
  if (!t) return 0
  return t.startOffset + localTime
}

/** Index of the chapter containing globalTime, or -1. Chapters are global ranges. */
export function chapterIndexAt(chapters: AbsChapter[], globalTime: number): number {
  if (!chapters || chapters.length === 0) return -1
  for (let i = 0; i < chapters.length; i++) {
    const c = chapters[i]
    const end = c.end || (chapters[i + 1]?.start ?? Infinity)
    if (globalTime >= c.start && globalTime < end) return i
  }
  // past the last boundary -> last chapter
  if (globalTime >= chapters[chapters.length - 1].start) return chapters.length - 1
  return -1
}

/** Chapter-boundary marks as fractions 0..1 of the whole book, for scrubber ticks. */
export function chapterTicks(chapters: AbsChapter[], total: number): number[] {
  if (!chapters || total <= 0) return []
  return chapters
    .map((c) => c.start / total)
    .filter((f) => f > 0 && f < 1)
}
