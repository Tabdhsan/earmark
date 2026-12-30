// Minimal inline SVG icons (no icon dependency). Inherit currentColor.
import { type ReactNode } from 'react'
type P = { size?: number; className?: string }
const S = ({ size = 24, className, children }: P & { children: ReactNode }) => (
  <svg width={size} height={size} viewBox="0 0 24 24" fill="none" stroke="currentColor"
    strokeWidth={2} strokeLinecap="round" strokeLinejoin="round" className={className}>{children}</svg>
)

export const Play = (p: P) => <S {...p}><polygon points="6 4 20 12 6 20 6 4" fill="currentColor" stroke="none" /></S>
export const Pause = (p: P) => <S {...p}><rect x="6" y="4" width="4" height="16" rx="1" fill="currentColor" stroke="none" /><rect x="14" y="4" width="4" height="16" rx="1" fill="currentColor" stroke="none" /></S>
export const Back = ({ label = '15', ...p }: P & { label?: string }) => (
  <svg width={p.size ?? 24} height={p.size ?? 24} viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth={1.8} strokeLinecap="round" strokeLinejoin="round" className={p.className}>
    <path d="M11 4 7 8l4 4" /><path d="M7 8h7a5 5 0 1 1 0 10H9" />
    <text x="12" y="16.5" fontSize="7" fill="currentColor" stroke="none" textAnchor="middle" fontWeight="700">{label}</text>
  </svg>
)
export const Fwd = ({ label = '30', ...p }: P & { label?: string }) => (
  <svg width={p.size ?? 24} height={p.size ?? 24} viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth={1.8} strokeLinecap="round" strokeLinejoin="round" className={p.className}>
    <path d="M13 4l4 4-4 4" /><path d="M17 8h-7a5 5 0 1 0 0 10h5" />
    <text x="12" y="16.5" fontSize="7" fill="currentColor" stroke="none" textAnchor="middle" fontWeight="700">{label}</text>
  </svg>
)
export const PrevCh = (p: P) => <S {...p}><polygon points="19 20 9 12 19 4 19 20" fill="currentColor" stroke="none" /><line x1="6" y1="4" x2="6" y2="20" /></S>
export const NextCh = (p: P) => <S {...p}><polygon points="5 4 15 12 5 20 5 4" fill="currentColor" stroke="none" /><line x1="18" y1="4" x2="18" y2="20" /></S>
export const ChevronDown = (p: P) => <S {...p}><polyline points="6 9 12 15 18 9" /></S>
export const ChevronLeft = (p: P) => <S {...p}><polyline points="15 18 9 12 15 6" /></S>
export const ListIcon = (p: P) => <S {...p}><line x1="8" y1="6" x2="21" y2="6" /><line x1="8" y1="12" x2="21" y2="12" /><line x1="8" y1="18" x2="21" y2="18" /><circle cx="3.5" cy="6" r="1" fill="currentColor" /><circle cx="3.5" cy="12" r="1" fill="currentColor" /><circle cx="3.5" cy="18" r="1" fill="currentColor" /></S>
export const Moon = (p: P) => <S {...p}><path d="M21 12.79A9 9 0 1 1 11.21 3 7 7 0 0 0 21 12.79z" /></S>
export const Gauge = (p: P) => <S {...p}><path d="M12 14a2 2 0 1 0 0-4 2 2 0 0 0 0 4z" fill="currentColor" stroke="none" /><path d="M12 14l3-3" /><path d="M3.5 18a9 9 0 1 1 17 0" /></S>
export const Book = (p: P) => <S {...p}><path d="M4 19.5A2.5 2.5 0 0 1 6.5 17H20" /><path d="M6.5 2H20v20H6.5A2.5 2.5 0 0 1 4 19.5v-15A2.5 2.5 0 0 1 6.5 2z" /></S>
export const LogOut = (p: P) => <S {...p}><path d="M9 21H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h4" /><polyline points="16 17 21 12 16 7" /><line x1="21" y1="12" x2="9" y2="12" /></S>
export const Bookmark = (p: P) => <S {...p}><path d="M19 21l-7-5-7 5V5a2 2 0 0 1 2-2h10a2 2 0 0 1 2 2z" /></S>
export const SpeechBubble = (p: P) => <S {...p}><path d="M21 15a2 2 0 0 1-2 2H7l-4 4V5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2z" /></S>
