import { useEffect, useState } from 'react'

/**
 * Single responsive breakpoint, mirroring Salvo's `isWide = width >= 700`
 * (ContentView.swift). We react to available width, never to a hardcoded
 * device size — so a folded iPhone Duo cover screen, a normal phone, landscape,
 * an unfolded Duo inner screen and a tablet all fall out naturally.
 *
 * < 700px  → single-column mobile layout
 * >= 700px → two-column where it helps
 */
const WIDE_QUERY = '(min-width: 700px)'

function match(q: string): boolean {
  if (typeof window === 'undefined' || !window.matchMedia) return false
  return window.matchMedia(q).matches
}

export function useIsWide(): boolean {
  const [wide, setWide] = useState(() => match(WIDE_QUERY))
  useEffect(() => {
    const mq = window.matchMedia(WIDE_QUERY)
    const on = () => setWide(mq.matches)
    on()
    // addEventListener for modern browsers; addListener fallback for older Safari
    if (mq.addEventListener) mq.addEventListener('change', on)
    else mq.addListener(on)
    return () => {
      if (mq.removeEventListener) mq.removeEventListener('change', on)
      else mq.removeListener(on)
    }
  }, [])
  return wide
}

/**
 * True when the browser reports two side-by-side viewport segments (a foldable
 * unfolded across a vertical seam). Used only to tighten the gutter onto the
 * seam; layout still works without it via the 700px breakpoint.
 */
export function useHorizontalSegments(): boolean {
  const [seam, setSeam] = useState(() => match('(horizontal-viewport-segments: 2)'))
  useEffect(() => {
    if (!window.matchMedia) return
    const mq = window.matchMedia('(horizontal-viewport-segments: 2)')
    const on = () => setSeam(mq.matches)
    on()
    if (mq.addEventListener) mq.addEventListener('change', on)
    else mq.addListener?.(on)
    return () => {
      if (mq.removeEventListener) mq.removeEventListener('change', on)
      else mq.removeListener?.(on)
    }
  }, [])
  return seam
}
