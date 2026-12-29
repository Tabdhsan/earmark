import { useState } from 'react'
import { AuthProvider, useAuth } from './auth/AuthContext'
import { PlayerProvider, usePlayer } from './player/PlayerContext'
import Login from './pages/Login'
import Library from './pages/Library'
import BookDetail from './pages/BookDetail'
import Player from './pages/Player'
import MiniPlayer from './components/MiniPlayer'

type Screen = { name: 'library' } | { name: 'detail'; itemId: string }

function Shell() {
  const { user, booted } = useAuth()
  const player = usePlayer()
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
      {player.ready && playerOpen && <Player onClose={() => setPlayerOpen(false)} />}
    </>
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
