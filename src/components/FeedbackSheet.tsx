import { useState } from 'react'
import { sendFeedback } from '../lib/api'
import { fmtTime } from '../lib/format'
import { haptic, useHaptic } from '../lib/haptics'
import { usePlayer } from '../player/PlayerContext'

type Status = { kind: 'idle' } | { kind: 'sending' } | { kind: 'sent'; identifier: string } | { kind: 'error'; message: string }

// The draft is stored so it survives a reload, or signing in again after the session expires.
const DRAFT_KEY = 'earmark.feedbackDraft'

function readDraft(): string {
  try { return localStorage.getItem(DRAFT_KEY) || '' } catch { return '' }
}

export default function FeedbackSheet({ open, screen, onClose }: {
  open: boolean
  screen: string
  onClose: () => void
}) {
  const player = usePlayer()
  const tap = useHaptic('light')
  const [text, setText] = useState(readDraft)
  const [status, setStatus] = useState<Status>({ kind: 'idle' })
  const sending = status.kind === 'sending'
  const sent = status.kind === 'sent'

  function changeText(t: string) {
    setText(t)
    try { localStorage.setItem(DRAFT_KEY, t) } catch { /* ignore */ }
  }

  async function send() {
    setStatus({ kind: 'sending' })
    try {
      const identifier = await sendFeedback(text, {
        version: __APP_BUILD__,
        screen,
        viewport: `${window.innerWidth}x${window.innerHeight}`,
        ...(player.item && {
          book: player.item.media.metadata.title || 'Untitled',
          position: fmtTime(player.position)
        })
      })
      changeText('')
      setStatus({ kind: 'sent', identifier })
      haptic('light') // Android only; on iOS the buzz comes from the tap on Send
    } catch (e) {
      setStatus({ kind: 'error', message: e instanceof Error ? e.message : "Couldn't send feedback." })
    }
  }

  function close() {
    if (sent) setStatus({ kind: 'idle' })
    onClose()
  }

  if (!open) return null

  return (
    <div className="fixed inset-0 z-50 flex items-end" onClick={close}>
      <div className="absolute inset-0" style={{ background: 'rgba(0,0,0,0.5)' }} />
      <div role="dialog" aria-modal="true" aria-label="Feedback"
        className="content-narrow relative rounded-t-3xl pb-safe"
        style={{ background: 'var(--bg-elev)' }} onClick={(e) => e.stopPropagation()}>
        {/* Send sits above the text box so the phone keyboard can't cover it. */}
        <div className="grid grid-cols-3 items-center px-5 pt-4 pb-3">
          <button onClick={close} className="justify-self-start text-sm no-tap-highlight" style={{ color: 'var(--accent)' }}>
            {sent ? 'Done' : 'Close'}
          </button>
          <h3 className="font-semibold text-center">Feedback</h3>
          {!sent && (
            <button ref={tap} onClick={send} disabled={sending || !text.trim()}
              className="justify-self-end px-4 py-1.5 rounded-full text-sm font-semibold no-tap-highlight text-[#0b0f17] disabled:opacity-40"
              style={{ background: 'var(--accent)' }}>
              {/* The span keeps React from wiping the iOS haptic overlay when the label changes. */}
              <span>{sending ? 'Sending…' : 'Send'}</span>
            </button>
          )}
        </div>
        <div className="px-5 pb-5">
          {sent ? (
            <p role="status" className="py-10 text-center text-lg font-semibold" style={{ color: 'var(--accent)' }}>
              Sent as {status.identifier}
            </p>
          ) : (
            <>
              {/* text-base: iOS zooms the page into inputs smaller than 16px. */}
              <textarea autoFocus rows={5} value={text} readOnly={sending} aria-label="Your feedback"
                onChange={(e) => changeText(e.target.value)}
                placeholder="What's broken or what would you change? The first line becomes the ticket title."
                className="block w-full resize-none rounded-xl p-3 text-base outline-none"
                style={{ background: 'var(--bg-elev2)', border: '1px solid var(--border)' }} />
              {status.kind === 'error' && (
                <p role="alert" className="mt-2 text-sm" style={{ color: '#ff9fb0' }}>{status.message}</p>
              )}
            </>
          )}
        </div>
      </div>
    </div>
  )
}
