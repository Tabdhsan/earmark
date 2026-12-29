import { useState } from 'react'
import { AuthProvider, useAuth } from './auth/AuthContext'
import { PlayerProvider, usePlayer } from './player/PlayerContext'
import { useIsWide } from './lib/useLayout'
import Login from './pages/Login'
import Library from './pages/Library'
import BookDetail from './pages/BookDetail'
import Player from './pages/Player'
import MiniPlayer from './components/MiniPlayer'
import { Book } from './components/icons'

type Screen = { name: 'library' } | { name: 'detail'; itemId: string }

function Shell() {
  const { user, booted } = useAuth()
  const player = usePlayer()
  const isWide = useIsWide()
  const [screen, setScreen] = useState<Screen>({ name: 'library' })
  const [playerOpen, setPlayerOpen] = useState(false)

  if (!booted) {
    return (
      <div className="min-h-full grid place-items-center">
        <div className="w-8 h-8 rounded-full border-2 spin" style={{ borderColor: 'var(--accent)', borderTopColor: 'transparent' }} />
      </div>
    )
  }

  if (!user) return <Login />

  // ---- WIDE (>=700px): two-column where it helps (Duo unfolded, tablets, landscape)
  if (isWide) {
    if (screen.name === 'detail') {
      return (
        <div className="h-[100dvh] content-wide two-pane px-safe">
          <div className="overflow-y-auto">
            <BookDetail
              itemId={screen.itemId}
              onBack={() => setScreen({ name: 'library' })}
              onOpenPlayer={() => { /* wide: the player pane reacts to player.ready */ }}
            />
          </div>
          <div className="overflow-hidden h-[100dvh]" style={{ borderLeft: '1px solid var(--border)' }}>
            {player.ready ? <Player variant="pane" /> : <EmptyPlayerPane />}
          </div>
        </div>
      )
    }
    // wide library
    return (
      <>
        <Library onOpenBook={(id) => setScreen({ name: 'detail', itemId: id })} />
        {player.ready && player.item && (
          <MiniPlayer onOpen={() => setScreen({ name: 'detail', itemId: player.item!.id })} />
        )}
      </>
    )
  }

  // ---- NARROW (<700px): single-column mobile layout (folded cover screen, phones)
  return (
    <>
      {screen.name === 'library' && (
        <Library onOpenBook={(id) => setScreen({ name: 'detail', itemId: id })} />
      )}
      {screen.name === 'detail' && (
        <BookDetail
          itemId={screen.itemId}
          onBack={() => setScreen({ name: 'library' })}
          onOpenPlayer={() => setPlayerOpen(true)}
        />
      )}

      {player.ready && !playerOpen && <MiniPlayer onOpen={() => setPlayerOpen(true)} />}
      {player.ready && playerOpen && <Player variant="overlay" onClose={() => setPlayerOpen(false)} />}
    </>
  )
}

function EmptyPlayerPane() {
  return (
    <div className="h-full flex flex-col items-center justify-center gap-3 px-8 text-center pb-safe pt-safe">
      <div className="w-16 h-16 rounded-2xl grid place-items-center" style={{ background: 'var(--bg-elev)' }}>
        <Book size={30} className="opacity-50" />
      </div>
      <p className="text-sm" style={{ color: 'var(--text-dim)' }}>
        Pick a book and press Play — the player appears here.
      </p>
    </div>
  )
}

export default function App() {
  return (
    <AuthProvider>
      <PlayerProvider>
        <div className="min-h-full">
          <Shell />
        </div>
      </PlayerProvider>
    </AuthProvider>
  )
}
