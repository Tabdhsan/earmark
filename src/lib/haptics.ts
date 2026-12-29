import { useCallback } from 'react'
import { hapticTrigger } from 'ios-haptics'

// Thin cross-platform haptics wrapper.
//
// iOS/iPadOS: uses `ios-haptics` (v3.4.0). Its `hapticTrigger(el)` lays a
// transparent <label> + hidden <input type="checkbox" switch> OVER the element,
// so toggling the switch rides the user's REAL tap. This matters: iOS 26.5
// tightened scripted switch clicks, so a haptic only fires from a genuine user
// gesture. We therefore ATTACH to the element (via a React ref) rather than
// calling a haptic imperatively inside a handler — the physical feedback comes
// from the real touch landing on the overlay, while the element's own onClick
// still fires normally (the overlay click bubbles to the button).
//
// Android / other: `navigator.vibrate(ms)` on a real click listener (a genuine
// gesture). Everywhere else (desktop, unsupported): silent no-op.

export type HapticStyle = 'light' | 'medium'
const VIBE_MS: Record<HapticStyle, number> = { light: 8, medium: 16 }

function isIOS(): boolean {
  if (typeof navigator === 'undefined') return false
  return (
    /iPad|iPhone|iPod/.test(navigator.userAgent) ||
    // iPadOS reports as MacIntel with touch
    (navigator.platform === 'MacIntel' && navigator.maxTouchPoints > 1)
  )
}

function canVibrate(): boolean {
  return typeof navigator !== 'undefined' && typeof navigator.vibrate === 'function'
}

const WIRED = '__earmarkHaptic'

/**
 * Attach subtle tap feedback to a real control element. Idempotent per element.
 * Pass null (React ref unmount) to no-op. On iOS the overlay is a child of the
 * element and is torn down automatically when React removes the element.
 */
export function hapticAttach(el: HTMLElement | null, style: HapticStyle = 'light'): void {
  if (!el) return
  if (isIOS()) {
    hapticTrigger(el) // guards against double-attach internally
    return
  }
  if (canVibrate()) {
    const marked = el as HTMLElement & { [WIRED]?: boolean }
    if (marked[WIRED]) return
    marked[WIRED] = true
    el.addEventListener('click', () => {
      try { navigator.vibrate(VIBE_MS[style]) } catch { /* ignore */ }
    })
  }
}

/**
 * React ref callback that wires haptics onto a button/row. Reuse one instance
 * across several controls in a component: `const tap = useHaptic(); ... ref={tap}`.
 */
export function useHaptic(style: HapticStyle = 'light') {
  return useCallback((el: HTMLElement | null) => hapticAttach(el, style), [style])
}

/**
 * Imperative fallback for cases where attaching a ref isn't practical. Works on
 * Android/other via navigator.vibrate; on iOS it is intentionally a no-op (the
 * scripted switch trick won't fire reliably — attach via useHaptic there).
 * Call this only from inside a real user-gesture handler.
 */
export function haptic(style: HapticStyle = 'light'): void {
  if (isIOS()) return
  if (canVibrate()) {
    try { navigator.vibrate(VIBE_MS[style]) } catch { /* ignore */ }
  }
}
