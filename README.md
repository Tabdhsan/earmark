# Earmark

A Libby-style audiobook player — a mobile-first PWA client for a self-hosted
[Audiobookshelf](https://www.audiobookshelf.org/) (ABS) server.

Log in with your ABS account, browse your library, and listen with a real
player: a full-book scrubber with chapter ticks, chapter navigation, variable
speed, a sleep timer, lock-screen controls, and progress that syncs back to the
server (so it stays in step with Plappa / the ABS web app).

## How it works

Earmark is a single-page app (Vite + React + TypeScript + Tailwind) served by a
tiny Express server. **The browser only ever talks to Earmark's own origin.**
The Express server reverse-proxies the ABS API (`/api`, `/login`, the audio
file stream and cover routes, etc.) to the real ABS server. Same origin → no
CORS, and your token travels only on your own device's requests.

Audio is played with a native `<audio>` element. A book in ABS is many audio
files; Earmark maps a single **global book position** across all of them
(`src/lib/audio.ts`, unit-tested) so the scrubber seeks across the whole book
and chapters (which are global time ranges) line up correctly.

### Key ABS facts used

- Auth: `POST /login {username,password}` → JWT at `response.user.token`.
  Sent as `Authorization: Bearer <jwt>`, or `?token=<jwt>` for `<audio>`/`<img>`.
- Per-file stream: `GET /api/items/:id/file/:ino` (supports HTTP Range).
- Progress: `PATCH /api/me/progress/:id {currentTime,duration,progress,isFinished}`,
  read back via `GET /api/me`.
- Cover: `GET /api/items/:id/cover`.

## Configuration

| Env var          | Default                       | Meaning                              |
| ---------------- | ----------------------------- | ------------------------------------ |
| `ABS_BASE_URL`   | `http://100.96.209.127:13378` | The Audiobookshelf server to proxy.  |
| `PORT`           | `8080`                        | Port Earmark listens on.             |
| `LINEAR_API_KEY` | _(unset)_                     | Optional. Linear API key for the in-app feedback button, which files a ticket in the Earmark project. Without it, feedback is off: the sheet opens, but sending shows an error. |

The Linear key stays on the server; the browser only calls Earmark's own
`POST /earmark/feedback`. That route lives in the Express server, so it isn't
available under `npm run dev`.

No secrets are baked in — login is interactive and the session lives in the
browser's `localStorage`.

## Run locally

```bash
npm install
npm run dev        # Vite dev server on :5173 (proxies ABS via vite.config.ts)
```

Or run the production server (serves the built SPA + proxy):

```bash
npm run build
PORT=8080 ABS_BASE_URL=http://100.96.209.127:13378 npm start
# open http://localhost:8080
```

## Test

```bash
npm test           # vitest — global-position-across-files + chapter math, feedback route
```

## Docker

```bash
docker build -t earmark .
docker run -d --name earmark --restart unless-stopped \
  -p 13390:8080 \
  -e ABS_BASE_URL=http://100.96.209.127:13378 \
  earmark
# open http://<host>:13390
```

## Deploy (jack-sparrow)

Deployed as its own container on `jack-sparrow`, published on port **13390**,
reachable over Tailscale at `http://100.96.209.127:13390`. From inside
jack-sparrow, `ABS_BASE_URL=http://localhost:13378` also works.

## PWA / iOS

Open the URL in Safari on iPhone → Share → **Add to Home Screen** for a
standalone app with an icon. Offline audio download is intentionally out of
scope for v1.
