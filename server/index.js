// Earmark server: serves the built SPA and reverse-proxies the Audiobookshelf
// API from the SAME origin. The browser only ever talks to this server, so
// there is no CORS, and tokens travel on the client's own requests.

import express from 'express'
import { createProxyMiddleware } from 'http-proxy-middleware'
import { fileURLToPath } from 'node:url'
import { dirname, join } from 'node:path'
import fs from 'node:fs'
import { feedbackRouter } from './feedback.js'

const __dirname = dirname(fileURLToPath(import.meta.url))
const DIST = join(__dirname, '..', 'dist')

const ABS_BASE_URL = (process.env.ABS_BASE_URL || 'http://100.96.209.127:13378').replace(/\/$/, '')
const PORT = Number(process.env.PORT || 8080)

const app = express()
app.disable('x-powered-by')

// Health check for container orchestration.
app.get('/healthz', (_req, res) => res.json({ ok: true, abs: ABS_BASE_URL }))

// In-app feedback → Linear. Earmark's own route, so it sits outside ABS_PREFIXES
// and goes before the proxy and the SPA fallback.
app.use('/earmark/feedback', feedbackRouter({
  absBaseUrl: ABS_BASE_URL,
  linearApiKey: process.env.LINEAR_API_KEY
}))

// Reverse proxy to Audiobookshelf. We mount at the ROOT and select routes with
// `pathFilter` (NOT app.use('/api', ...)): mounting on a path makes Express strip
// the prefix, which http-proxy-middleware v3 then forwards without it (so
// /api/libraries would hit ABS /libraries and 404). pathFilter preserves the
// full original path. ws:true keeps socket.io working; streaming/Range requests
// pass through untouched (no buffering).
const ABS_PREFIXES = ['/api', '/login', '/logout', '/public', '/s', '/status', '/ping', '/auth', '/feed', '/hls', '/socket.io']
const proxy = createProxyMiddleware({
  target: ABS_BASE_URL,
  changeOrigin: true,
  ws: true,
  xfwd: true,
  proxyTimeout: 0,
  timeout: 0,
  pathFilter: (path) => ABS_PREFIXES.some((p) => path === p || path.startsWith(p + '/') || path.startsWith(p + '?'))
})
app.use(proxy)

// Static SPA.
app.use(express.static(DIST, { index: false, maxAge: '1h' }))

// SPA fallback: anything else returns index.html (client-side routing / PWA).
app.get('*', (_req, res) => {
  const indexFile = join(DIST, 'index.html')
  if (fs.existsSync(indexFile)) return res.sendFile(indexFile)
  res
    .status(503)
    .send('Earmark build not found. Run `npm run build` first (expected dist/index.html).')
})

const server = app.listen(PORT, '0.0.0.0', () => {
  console.log(`[earmark] listening on :${PORT} → proxying ABS at ${ABS_BASE_URL}`)
})
// Needed so large audio streams aren't cut off by Node's default header/idle timeouts.
server.requestTimeout = 0
server.headersTimeout = 0
