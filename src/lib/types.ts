// ABS API shapes (only the fields Earmark uses). Verified against audiobookshelf
// server source (AudioTrack.toJSON, library item "old JSON expanded").

export interface AbsLibrary {
  id: string
  name: string
  mediaType: string
}

export interface AbsChapter {
  id: number
  start: number // global seconds
  end: number // global seconds
  title: string
}

export interface AbsAudioFile {
  index: number
  ino: string
  duration: number // seconds
  metadata?: { filename?: string }
}

export interface AbsMetadata {
  title?: string
  titleIgnorePrefix?: string
  authorName?: string
  narratorName?: string
  seriesName?: string
  description?: string
}

export interface AbsMediaProgress {
  libraryItemId: string
  currentTime: number
  duration: number
  progress: number // 0..1
  isFinished: boolean
}

export interface AbsLibraryItem {
  id: string
  media: {
    coverPath?: string | null
    duration?: number
    numAudioFiles?: number
    metadata: AbsMetadata
    audioFiles?: AbsAudioFile[]
    chapters?: AbsChapter[]
  }
}

export interface AbsUser {
  id: string
  username: string
  token: string
  mediaProgress?: AbsMediaProgress[]
}
