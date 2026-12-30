// In-app feedback: turns a message from a signed-in user into a Linear issue.
// Runs on the server so the Linear key never reaches the browser.

import express from 'express'

const LINEAR_URL = 'https://api.linear.app/graphql'
const TEAM_ID = '5a45843c-574a-4a91-8118-f5c22553b3a0' // Platform (PLA)
const PROJECT_ID = '013e26b7-27a2-4745-b13a-a1295ee196d4' // Earmark
const REPO_LABEL_ID = '4ad7bb7e-a03c-4030-9c37-1f4813e7d187' // Repo: Earmark
const AGENT_READY_LABEL_ID = 'a7cda70d-8260-49b6-9d9a-5a315c907de3' // agent-ready
const TODO_STATE_ID = 'dcc65778-4f85-4b76-86bc-0b1c97aa09eb' // PLA Todo: the dispatcher's queue

const MAX_MESSAGE = 5000
const MAX_TITLE = 70
const TIMEOUT_MS = 10_000

const ISSUE_CREATE = `mutation($input: IssueCreateInput!) {
  issueCreate(input: $input) { success issue { identifier } }
}`

/** An error whose message is safe to show in the app. */
class FeedbackError extends Error {
  constructor(status, message) {
    super(message)
    this.status = status
  }
}

/** First line with text, at most 70 characters (counting an emoji as one). */
export function feedbackTitle(message) {
  const chars = [...message.trim().split(/\r?\n/)[0].trim()]
  return chars.length > MAX_TITLE ? chars.slice(0, MAX_TITLE - 1).join('') + '…' : chars.join('')
}

/** One line about where the message came from. `context` is client input: keep values short and on one line. */
function footer(context, userAgent) {
  const field = (key) => String(context?.[key] ?? '').replace(/\s+/g, ' ').trim().slice(0, 200)
  const book = field('book')
  return [
    `Earmark ${field('version') || 'unknown version'}`,
    `screen: ${field('screen') || 'unknown'}`,
    book && `book: ${book} at ${field('position') || '0:00'}`,
    userAgent || 'unknown browser',
    `viewport ${field('viewport') || 'unknown'}`,
    `${new Date().toISOString().slice(0, 16).replace('T', ' ')} UTC`
  ].filter(Boolean).join(' · ')
}

/** Throws unless ABS accepts the caller's token. */
async function checkSignedIn(absBaseUrl, authorization) {
  const signedOut = new FeedbackError(401, 'Your session has expired. Sign in again to send feedback.')
  if (!authorization?.startsWith('Bearer ')) throw signedOut
  let status
  try {
    const res = await fetch(`${absBaseUrl}/api/me`, {
      headers: { Authorization: authorization },
      redirect: 'manual', // a redirect to a login page isn't a valid session
      signal: AbortSignal.timeout(TIMEOUT_MS)
    })
    status = res.status
    await res.body?.cancel()
  } catch (e) {
    console.error('[earmark] feedback: ABS sign-in check failed:', e.message)
  }
  if (status === 200) return
  if (status === 401 || status === 403 || (status >= 300 && status < 400)) throw signedOut
  if (status) console.error(`[earmark] feedback: ABS sign-in check returned HTTP ${status}`)
  throw new FeedbackError(502, "Couldn't check your sign-in with Audiobookshelf. Try again in a moment.")
}

/** Creates the issue and returns its identifier, e.g. "PLA-123". */
async function createIssue(apiKey, title, description) {
  let res, body
  try {
    res = await fetch(LINEAR_URL, {
      method: 'POST',
      headers: { Authorization: apiKey, 'Content-Type': 'application/json' },
      body: JSON.stringify({
        query: ISSUE_CREATE,
        variables: {
          input: {
            teamId: TEAM_ID,
            projectId: PROJECT_ID,
            // agent-ready + Todo: the Linear dispatcher starts an agent on it. Tabish reviews the PR.
            labelIds: [REPO_LABEL_ID, AGENT_READY_LABEL_ID],
            stateId: TODO_STATE_ID,
            title,
            description
          }
        }
      }),
      signal: AbortSignal.timeout(TIMEOUT_MS)
    })
    body = await res.json()
  } catch (e) {
    console.error('[earmark] feedback: no usable reply from Linear:', e.message)
    throw new FeedbackError(502, "Linear didn't confirm the ticket. It may exist already, so check before sending again.")
  }
  const identifier = body?.data?.issueCreate?.issue?.identifier
  if (identifier) return identifier
  console.error(`[earmark] feedback: Linear refused the issue: HTTP ${res.status} ${body?.errors?.[0]?.message ?? ''}`)
  throw new FeedbackError(502, "Linear didn't accept the ticket. Try again later.")
}

/** POST / {message, context} → {identifier}, or {error} with a 4xx/5xx status. */
export function feedbackRouter({ absBaseUrl, linearApiKey }) {
  const router = express.Router()

  router.post(
    '/',
    (req, _res, next) => {
      checkSignedIn(absBaseUrl, req.get('authorization')).then(() => next(), next)
    },
    express.json({ limit: '100kb' }),
    (req, res, next) => {
      const message = typeof req.body?.message === 'string' ? req.body.message.trim() : ''
      if (!message) throw new FeedbackError(400, 'Write something first.')
      if (message.length > MAX_MESSAGE) {
        throw new FeedbackError(400, 'That message is too long. Keep it to 5,000 characters or fewer.')
      }
      if (!linearApiKey) throw new FeedbackError(503, "Feedback isn't configured on this server")

      const description = `${message}\n\n---\n${footer(req.body.context, req.get('user-agent'))}`
      createIssue(linearApiKey, feedbackTitle(message), description)
        .then((identifier) => res.json({ identifier }), next)
    }
  )

  router.use((err, _req, res, _next) => {
    if (err instanceof FeedbackError) return res.status(err.status).json({ error: err.message })
    // Anything else comes from express.json(): malformed or oversized body.
    res.status(400).json({ error: "Couldn't read that message." })
  })

  return router
}
