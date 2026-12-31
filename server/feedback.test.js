import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import express from 'express'
import { spawn } from 'node:child_process'
import { createServer } from 'node:http'
import { fileURLToPath } from 'node:url'
import { feedbackRouter, feedbackTitle } from './feedback.js'

const ABS = 'http://abs.test'
const LINEAR = 'https://api.linear.app/graphql'
const realFetch = globalThis.fetch

const json = (status, body) => new Response(JSON.stringify(body), { status })
const created = () => json(200, { data: { issueCreate: { success: true, issue: { identifier: 'PLA-123' } } } })

let server
let url
let absReply
let linearReply
let calls

function listen(handler) {
  return new Promise((resolve) => {
    const s = createServer(handler).listen(0, '127.0.0.1', () => resolve(s))
  })
}

async function start(linearApiKey = 'test-key') {
  const app = express()
  app.use('/earmark/feedback', feedbackRouter({ absBaseUrl: ABS, linearApiKey }))
  server = await listen(app)
  url = `http://127.0.0.1:${server.address().port}/earmark/feedback`
}

function send(body, headers = { Authorization: 'Bearer good' }) {
  return realFetch(url, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', 'User-Agent': 'TestPhone/1.0', ...headers },
    body: typeof body === 'string' ? body : JSON.stringify(body)
  })
}

const linearCalls = () => calls.filter((c) => c.url === LINEAR)

beforeEach(() => {
  calls = []
  absReply = (init) => (init.headers.Authorization === 'Bearer good' ? json(200, { id: 'u1' }) : json(401, {}))
  linearReply = created
  // Every outbound call the route makes lands here; an unknown URL fails the test.
  vi.stubGlobal('fetch', async (target, init) => {
    calls.push({ url: String(target), init })
    if (target === `${ABS}/api/me`) return absReply(init)
    if (target === LINEAR) return linearReply(init)
    throw new Error(`unexpected network call: ${target}`)
  })
  vi.spyOn(console, 'error').mockImplementation(() => {})
})

afterEach(() => {
  vi.unstubAllGlobals()
  vi.restoreAllMocks()
  server?.close()
  server = undefined
})

describe('POST /earmark/feedback', () => {
  it('files the message in the Earmark project and returns the identifier', async () => {
    vi.spyOn(Date.prototype, 'toISOString').mockReturnValue('2026-12-30T14:05:09.000Z')
    await start()
    const message = 'Skip button is "too small"\nHard to hit while walking.'
    const res = await send({
      message,
      context: { version: '1.0.0', screen: 'player', book: 'Dune', position: '1:02:05', viewport: '390x844' }
    })

    expect(res.status).toBe(200)
    expect(await res.json()).toEqual({ identifier: 'PLA-123' })

    expect(linearCalls()).toHaveLength(1)
    const { init } = linearCalls()[0]
    expect(init.headers.Authorization).toBe('test-key')
    const { query, variables } = JSON.parse(init.body)
    expect(query).toContain('issueCreate')
    expect(query).not.toContain('too small')
    // Exact match: Repo + agent-ready labels and Todo, so the dispatcher picks it up.
    expect(variables.input).toEqual({
      teamId: '5a45843c-574a-4a91-8118-f5c22553b3a0',
      projectId: '013e26b7-27a2-4745-b13a-a1295ee196d4',
      labelIds: ['4ad7bb7e-a03c-4030-9c37-1f4813e7d187', 'a7cda70d-8260-49b6-9d9a-5a315c907de3'],
      stateId: 'dcc65778-4f85-4b76-86bc-0b1c97aa09eb',
      title: 'Skip button is "too small"',
      description:
        `${message}\n\n---\n` +
        'Earmark 1.0.0 · screen: player · book: Dune at 1:02:05 · TestPhone/1.0 · viewport 390x844 · 2026-12-30 14:05 UTC'
    })
  })

  it('leaves the book out of the footer when none is loaded', async () => {
    await start()
    await send({ message: 'Idea', context: { version: '1.0.0', screen: 'library', viewport: '390x844' } })
    const { description } = JSON.parse(linearCalls()[0].init.body).variables.input
    expect(description).toContain('screen: library · TestPhone/1.0')
    expect(description).not.toContain('book:')
  })

  it.each([
    ['a token ABS rejects', { Authorization: 'Bearer bad' }],
    ['no token', {}]
  ])('returns 401 for %s', async (_name, headers) => {
    await start()
    const res = await send({ message: 'Hi' }, headers)
    expect(res.status).toBe(401)
    expect((await res.json()).error).toMatch(/sign in/i)
    expect(linearCalls()).toHaveLength(0)
  })

  it("doesn't take a redirect to a login page as a valid token", async () => {
    absReply = (init) => {
      expect(init.redirect).toBe('manual')
      return new Response(null, { status: 302, headers: { Location: '/login' } })
    }
    await start()
    expect((await send({ message: 'Hi' })).status).toBe(401)
  })

  it.each([
    ['is down', () => { throw new TypeError('fetch failed') }],
    ['is rate limiting', () => json(429, {})]
  ])('returns 502, not 401, when ABS %s', async (_name, reply) => {
    absReply = reply
    await start()
    const res = await send({ message: 'Hi' })
    expect(res.status).toBe(502)
    expect(linearCalls()).toHaveLength(0)
  })

  it.each([
    ['empty text', { message: '' }, /write something/i],
    ['only whitespace', { message: ' \n ' }, /write something/i],
    ['a missing message', {}, /write something/i],
    ['a non-text message', { message: { a: 1 } }, /write something/i],
    ['5,001 characters', { message: 'x'.repeat(5001) }, /5,000/],
    ['broken JSON', '{"message":', /couldn't read/i]
  ])('returns 400 for %s', async (_name, body, error) => {
    await start()
    const res = await send(body)
    expect(res.status).toBe(400)
    expect((await res.json()).error).toMatch(error)
    expect(linearCalls()).toHaveLength(0)
  })

  it('accepts exactly 5,000 characters', async () => {
    await start()
    expect((await send({ message: '本'.repeat(5000) })).status).toBe(200)
  })

  it('says so when no Linear key is set', async () => {
    await start('')
    const res = await send({ message: 'Hi' })
    expect(res.status).toBe(503)
    expect(await res.json()).toEqual({ error: "Feedback isn't configured on this server" })
    expect(linearCalls()).toHaveLength(0)
  })

  it.each([
    ['GraphQL errors', () => json(200, { errors: [{ message: 'nope' }] }), /didn't accept/],
    ['success: false', () => json(200, { data: { issueCreate: { success: false, issue: null } } }), /didn't accept/],
    ['a non-JSON reply', () => new Response('<html>', { status: 503 }), /may exist already/],
    ['a network failure', () => { throw new TypeError('fetch failed') }, /may exist already/]
  ])('returns 502 when Linear answers with %s', async (_name, reply, error) => {
    linearReply = reply
    await start()
    const res = await send({ message: 'Hi' })
    expect(res.status).toBe(502)
    expect((await res.json()).error).toMatch(error)
  })
})

describe('feedbackTitle', () => {
  it('uses the first line that has text', () => {
    expect(feedbackTitle('\n  Crash on seek  \r\nmore')).toBe('Crash on seek')
  })
  it('keeps 70 characters and cuts 71 to 70 with an ellipsis', () => {
    expect(feedbackTitle('a'.repeat(70))).toBe('a'.repeat(70))
    expect(feedbackTitle('a'.repeat(71))).toBe('a'.repeat(69) + '…')
  })
  it("doesn't split an emoji at the cut", () => {
    expect(feedbackTitle('a'.repeat(68) + '🎧🎧🎧')).toBe('a'.repeat(68) + '🎧…')
  })
})

// The real server/index.js, so the route's place relative to the ABS proxy and
// the SPA fallback is covered too. No Linear key, so nothing can be filed.
describe('server/index.js', () => {
  it('serves the feedback route itself instead of proxying it', async () => {
    const seen = []
    server = await listen((req, res) => { seen.push(`${req.method} ${req.url}`); res.end('{}') })
    const probe = await listen()
    const port = probe.address().port
    await new Promise((r) => probe.close(r))

    const child = spawn(process.execPath, [fileURLToPath(new URL('./index.js', import.meta.url))], {
      env: {
        ...process.env,
        PORT: String(port),
        ABS_BASE_URL: `http://127.0.0.1:${server.address().port}`,
        LINEAR_API_KEY: ''
      }
    })
    try {
      await new Promise((resolve, reject) => {
        child.stdout.on('data', (d) => String(d).includes('listening') && resolve())
        child.on('exit', (code) => reject(new Error(`server exited with ${code}`)))
      })
      url = `http://127.0.0.1:${port}/earmark/feedback`
      const res = await send({ message: 'Hi' })
      expect(res.status).toBe(503)
      expect(await res.json()).toEqual({ error: "Feedback isn't configured on this server" })
      expect(seen).toEqual(['GET /api/me'])
      expect((await realFetch(`http://127.0.0.1:${port}/healthz`)).status).toBe(200)
    } finally {
      child.kill()
    }
  })
})
