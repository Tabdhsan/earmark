import { describe, it, expect } from 'vitest'
import {
  buildTracks,
  totalDuration,
  locate,
  toGlobal,
  chapterIndexAt,
  chapterTicks
} from '../lib/audio'
import type { AbsAudioFile, AbsChapter } from '../lib/types'

// A Ready Player One-shaped fixture: 41 audio files (Intro / Chapter 1..39 / Outro),
// one chapter per file (the common ABS layout). Durations vary so offset math is
// genuinely exercised rather than trivially uniform.
const ITEM = '07a00d60-f808-472c-87b7-616a92e84b3c'

function makeFixture() {
  const titles = ['Intro', ...Array.from({ length: 39 }, (_, i) => `Chapter ${i + 1}`), 'Outro']
  // deterministic pseudo-random-ish durations, 8–30 min
  const durations = titles.map((_, i) => 480 + ((i * 137) % 1320))
  const audioFiles: AbsAudioFile[] = titles.map((t, i) => ({
    index: i + 1,
    ino: `ino_${i + 1}`,
    duration: durations[i],
    metadata: { filename: `${String(i + 1).padStart(2, '0')} - ${t}.mp3` }
  }))
  // Chapters are GLOBAL ranges aligned to file boundaries
  const chapters: AbsChapter[] = []
  let off = 0
  titles.forEach((t, i) => {
    chapters.push({ id: i, start: off, end: off + durations[i], title: t })
    off += durations[i]
  })
  return { titles, durations, audioFiles, chapters, total: off }
}

describe('buildTracks', () => {
  it('produces 41 ordered tracks with cumulative offsets and correct stream URLs', () => {
    const { audioFiles, durations } = makeFixture()
    const tracks = buildTracks(ITEM, audioFiles)
    expect(tracks).toHaveLength(41)
    expect(tracks[0].startOffset).toBe(0)
    expect(tracks[0].url).toBe(`/api/items/${ITEM}/file/ino_1`)
    let acc = 0
    for (let i = 0; i < tracks.length; i++) {
      expect(tracks[i].startOffset).toBeCloseTo(acc, 6)
      acc += durations[i]
    }
    expect(totalDuration(tracks)).toBeCloseTo(acc, 6)
  })

  it('sorts out-of-order audioFiles by index', () => {
    const { audioFiles } = makeFixture()
    const shuffled = [...audioFiles].reverse()
    const tracks = buildTracks(ITEM, shuffled)
    expect(tracks.map((t) => t.index)).toEqual(tracks.map((_, i) => i + 1))
    expect(tracks[0].startOffset).toBe(0)
  })

  it('appends a token query string when provided', () => {
    const { audioFiles } = makeFixture()
    const tracks = buildTracks(ITEM, audioFiles, '?token=abc')
    expect(tracks[2].url).toBe(`/api/items/${ITEM}/file/ino_3?token=abc`)
  })
})

describe('locate / toGlobal round-trip', () => {
  it('maps the start of the book to track 0, local 0', () => {
    const { audioFiles } = makeFixture()
    const tracks = buildTracks(ITEM, audioFiles)
    expect(locate(tracks, 0)).toEqual({ trackIndex: 0, localTime: 0 })
  })

  it('maps a global time inside file 3 correctly', () => {
    const { audioFiles, durations } = makeFixture()
    const tracks = buildTracks(ITEM, audioFiles)
    const startOfFile3 = durations[0] + durations[1] // offset of index 3
    const g = startOfFile3 + 42
    const loc = locate(tracks, g)
    expect(loc.trackIndex).toBe(2)
    expect(loc.localTime).toBeCloseTo(42, 6)
    expect(toGlobal(tracks, loc.trackIndex, loc.localTime)).toBeCloseTo(g, 6)
  })

  it('round-trips every file boundary exactly', () => {
    const { audioFiles } = makeFixture()
    const tracks = buildTracks(ITEM, audioFiles)
    for (const t of tracks) {
      const loc = locate(tracks, t.startOffset)
      expect(toGlobal(tracks, loc.trackIndex, loc.localTime)).toBeCloseTo(t.startOffset, 6)
    }
  })

  it('clamps negative and beyond-end positions', () => {
    const { audioFiles, total } = makeFixture()
    const tracks = buildTracks(ITEM, audioFiles)
    expect(locate(tracks, -500)).toEqual({ trackIndex: 0, localTime: 0 })
    const end = locate(tracks, total + 9999)
    expect(end.trackIndex).toBe(40)
    expect(end.localTime).toBeCloseTo(tracks[40].duration, 6)
  })

  it('resolves a time exactly on a boundary to the next track start', () => {
    const { audioFiles, durations } = makeFixture()
    const tracks = buildTracks(ITEM, audioFiles)
    const boundary = durations[0] // exact start of track index 2
    const loc = locate(tracks, boundary)
    expect(loc.trackIndex).toBe(1)
    expect(loc.localTime).toBeCloseTo(0, 6)
  })
})

describe('chapterIndexAt', () => {
  it('finds the correct chapter for a mid-book position', () => {
    const { chapters, durations } = makeFixture()
    const insideChapter5 = durations.slice(0, 5).reduce((a, b) => a + b, 0) + 10
    expect(chapterIndexAt(chapters, insideChapter5)).toBe(5)
  })

  it('returns 0 at the very start and last index past the end', () => {
    const { chapters, total } = makeFixture()
    expect(chapterIndexAt(chapters, 0)).toBe(0)
    expect(chapterIndexAt(chapters, total + 100)).toBe(40)
  })

  it('returns -1 for empty chapter list', () => {
    expect(chapterIndexAt([], 10)).toBe(-1)
  })
})

describe('chapterTicks', () => {
  it('returns interior boundary fractions in (0,1)', () => {
    const { chapters, total } = makeFixture()
    const ticks = chapterTicks(chapters, total)
    expect(ticks).toHaveLength(40) // 41 chapters -> 40 interior boundaries
    expect(Math.min(...ticks)).toBeGreaterThan(0)
    expect(Math.max(...ticks)).toBeLessThan(1)
  })
})
