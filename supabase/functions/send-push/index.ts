// Supabase Edge Function: send-push
//
// Delivers one queued push notification to every device it is meant for.
// The database queues it (public.notification_queue, via
// enqueue_notification()) and calls this function through pg_net with
// {"id": <queue id>}; pg_cron's retry_notifications() calls it again for rows
// that are still unsent. For that queue row it:
//   1. checks the x-push-secret header with push_secret_matches() (the shared
//      secret lives only in Vault, as push_webhook_secret);
//   2. skips the row if it was already sent;
//   3. asks notification_messages(<id>) for one message per device (token,
//      environment, title, body, data). Every recipient rule and all wording
//      live in SQL. Devices listed in the row's delivered_tokens were reached
//      by an earlier attempt and are skipped, so a retry never alerts them
//      twice;
//   4. sends each message to APNs over HTTP/2 (token auth: an ES256 JWT cached
//      for 50 minutes), 10 at a time, and deletes device tokens APNs reports
//      as dead (410, or 400 BadDeviceToken / DeviceTokenNotForTopic /
//      Unregistered);
//   5. marks the row sent when every message was delivered or its dead token
//      was removed. Otherwise it adds 1 to attempts, records last_error and
//      adds the devices it did reach to delivered_tokens, so the retry job
//      later tries only the devices that failed. (Against a queue table
//      without the delivered_tokens column, a row that reached anyone is
//      marked sent instead, with last_error, because a retry would alert
//      everyone again.)
//
// Responses: 401 {"error":...} when the secret is missing or wrong (nothing is
// read or written); 405 for anything but POST; 400 when the body has no valid
// id; 500 when the queue row can't be read or updated; otherwise 200 with
// {"skipped":"<reason>"} or {"sent":n,"removed":n,"failed":n}. APNs problems,
// missing APNs secrets included, are recorded on the row and still answer 200.
//
// Deploy with "Verify JWT" = OFF (pg_net calls this without a Supabase JWT;
// the request is authenticated by the x-push-secret header instead).
// Required secrets: APNS_KEY_P8 (the whole .p8 file, BEGIN/END lines
// included), APNS_KEY_ID. Optional: APNS_TEAM_ID (default HUVA93YCH5),
// APNS_BUNDLE_ID (default com.Olivier.Dukes).
// (SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY are auto-provided.)

import { createClient } from 'https://esm.sh/@supabase/supabase-js@2'

const admin = createClient(
  Deno.env.get('SUPABASE_URL') as string,
  Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') as string,
)

const APNS_KEY_P8 = Deno.env.get('APNS_KEY_P8') ?? ''
const APNS_KEY_ID = (Deno.env.get('APNS_KEY_ID') ?? '').trim()
const APNS_TEAM_ID = (Deno.env.get('APNS_TEAM_ID') ?? '').trim() || 'HUVA93YCH5'
const APNS_BUNDLE_ID = (Deno.env.get('APNS_BUNDLE_ID') ?? '').trim() || 'com.Olivier.Dukes'

const APNS_PRODUCTION_HOST = 'https://api.push.apple.com'
const APNS_SANDBOX_HOST = 'https://api.sandbox.push.apple.com'

// 400 reasons that mean the device token will never work again (with 410,
// which always does).
const DEAD_TOKEN_REASONS: ReadonlySet<string> = new Set([
  'BadDeviceToken',
  'DeviceTokenNotForTopic',
  'Unregistered',
])

const SEND_CONCURRENCY = 10
const APNS_TIMEOUT_MS = 10 * 1000
const PROVIDER_TOKEN_TTL_MS = 50 * 60 * 1000
const MAX_ERROR_LENGTH = 300

const UNAUTHORIZED = 'Not authorized.'
const BAD_REQUEST = 'The request needs a notification id.'
const GENERIC_ERROR = 'The notification could not be processed.'

type QueueRow = {
  id: number
  kind: string
  sent_at: string | null
  attempts: number | null
  // Tokens an earlier attempt of this row already reached (or removed as
  // dead). The key is absent when the table has no such column (the row is
  // read with select('*'); see hasDeliveryTracking).
  delivered_tokens?: string[] | null
}

// One row of notification_messages(queue_id).
type MessageRow = {
  token: string
  environment: string
  title: string | null
  body: string | null
  data: unknown
}

type Outcome = { kind: 'sent' } | { kind: 'removed' } | { kind: 'failed'; error: string }

type Tally = { sent: number; removed: number; failed: number }

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json' },
  })
}

function errorMessage(e: unknown): string {
  return e instanceof Error ? e.message : String(e)
}

function truncate(text: string): string {
  return text.length > MAX_ERROR_LENGTH ? `${text.slice(0, MAX_ERROR_LENGTH - 1)}…` : text
}

function isPlainObject(value: unknown): value is Record<string, unknown> {
  return typeof value === 'object' && value !== null && !Array.isArray(value)
}

// Reads {"id": <queue id>}. The id is a positive integer, sent as a JSON
// number (or, tolerated, a string of digits). Anything else is null.
async function readQueueId(req: Request): Promise<number | null> {
  let parsed: unknown
  try {
    parsed = JSON.parse(await req.text())
  } catch {
    return null
  }
  if (!isPlainObject(parsed)) return null
  const id = parsed.id
  if (typeof id === 'number' && Number.isSafeInteger(id) && id > 0) return id
  if (typeof id === 'string' && /^[1-9][0-9]{0,15}$/.test(id) && Number.isSafeInteger(Number(id))) return Number(id)
  return null
}

// ----------------------------------------------------------------------------
// APNs provider token (JWT, ES256).
// ----------------------------------------------------------------------------

// Module-level cache: survives between requests on a warm instance. APNs wants
// a provider token refreshed no more than every 20 and at least every 60
// minutes. Concurrent requests on one instance share a single signing.
let providerToken: { jwt: string; expiresAt: number } | null = null
let providerTokenInFlight: Promise<string> | null = null

function base64Url(bytes: Uint8Array): string {
  let binary = ''
  for (const byte of bytes) binary += String.fromCharCode(byte)
  return btoa(binary).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '')
}

function base64UrlJson(value: unknown): string {
  return base64Url(new TextEncoder().encode(JSON.stringify(value)))
}

// The .p8 file is a PEM-wrapped PKCS#8 P-256 key. Also accepts a one-line
// paste where the line breaks became literal "\n" sequences.
async function importSigningKey(pem: string): Promise<CryptoKey> {
  const base64 = pem
    .replace(/\\[nrt]/g, '')
    .replace(/-----(BEGIN|END)[^-]*-----/g, '')
    .replace(/[^A-Za-z0-9+/=]/g, '')
  const der = Uint8Array.from(atob(base64), (char) => char.charCodeAt(0))
  return await crypto.subtle.importKey('pkcs8', der, { name: 'ECDSA', namedCurve: 'P-256' }, false, ['sign'])
}

async function signProviderToken(): Promise<string> {
  const key = await importSigningKey(APNS_KEY_P8)
  const issuedAt = Date.now()
  const header = base64UrlJson({ alg: 'ES256', kid: APNS_KEY_ID })
  const claims = base64UrlJson({ iss: APNS_TEAM_ID, iat: Math.floor(issuedAt / 1000) })
  const signingInput = `${header}.${claims}`
  // WebCrypto's ECDSA signature is already raw r||s (64 bytes for P-256),
  // which is exactly the JWS ES256 format; no DER unwrapping needed.
  const signature = await crypto.subtle.sign(
    { name: 'ECDSA', hash: 'SHA-256' },
    key,
    new TextEncoder().encode(signingInput),
  )
  const jwt = `${signingInput}.${base64Url(new Uint8Array(signature))}`
  providerToken = { jwt, expiresAt: issuedAt + PROVIDER_TOKEN_TTL_MS }
  return jwt
}

function currentProviderToken(): Promise<string> {
  if (providerToken && providerToken.expiresAt > Date.now()) return Promise.resolve(providerToken.jwt)
  if (!providerTokenInFlight) {
    providerTokenInFlight = signProviderToken().finally(() => {
      providerTokenInFlight = null
    })
  }
  return providerTokenInFlight
}

// APNs rejected this token (expired or invalid): sign a fresh one next time.
function forgetProviderToken(jwt: string): void {
  if (providerToken?.jwt === jwt) providerToken = null
}

// ----------------------------------------------------------------------------
// Sending
// ----------------------------------------------------------------------------

// Rows with a usable token, one per token.
function usableMessages(rows: MessageRow[]): MessageRow[] {
  const seen = new Set<string>()
  const usable: MessageRow[] = []
  for (const row of rows) {
    if (!isPlainObject(row) || typeof row.token !== 'string' || row.token === '' || seen.has(row.token)) continue
    seen.add(row.token)
    usable.push(row)
  }
  return usable
}

// {"aps":{"alert":{"title","body"},"sound":"default"}, ...data}. aps is set
// last so a data key can never replace it.
function apnsPayload(message: MessageRow): Record<string, unknown> {
  const data = isPlainObject(message.data) ? message.data : {}
  return {
    ...data,
    aps: {
      alert: { title: message.title ?? '', body: message.body ?? '' },
      sound: 'default',
    },
  }
}

// APNs error bodies are {"reason":"BadDeviceToken"} (410s add "timestamp").
function apnsReason(text: string): string {
  try {
    const reason = (JSON.parse(text) as { reason?: unknown }).reason
    return typeof reason === 'string' ? reason : ''
  } catch {
    return ''
  }
}

// Sends one message. Never throws: every problem becomes a 'failed' outcome.
async function deliver(message: MessageRow, jwt: string, queueId: number): Promise<Outcome> {
  try {
    const host = message.environment === 'sandbox' ? APNS_SANDBOX_HOST : APNS_PRODUCTION_HOST
    let response: Response
    try {
      // Deno's fetch negotiates HTTP/2 with APNs over TLS (ALPN).
      response = await fetch(`${host}/3/device/${encodeURIComponent(message.token)}`, {
        method: 'POST',
        headers: {
          authorization: `bearer ${jwt}`,
          'apns-topic': APNS_BUNDLE_ID,
          'apns-push-type': 'alert',
          'apns-priority': '10',
          // Only tidies Notification Center: if this queue row ever reaches a
          // device twice, the second one replaces the first entry there. It
          // does NOT stop a second banner or sound; skipping the devices in
          // delivered_tokens on a retry is what prevents that.
          'apns-collapse-id': `dukes-${queueId}`,
          'content-type': 'application/json',
        },
        body: JSON.stringify(apnsPayload(message)),
        signal: AbortSignal.timeout(APNS_TIMEOUT_MS),
      })
    } catch (e) {
      return { kind: 'failed', error: `network: ${errorMessage(e)}` }
    }

    const text = await response.text().catch(() => '')
    if (response.ok) return { kind: 'sent' }

    const reason = apnsReason(text)
    if (response.status === 410 || (response.status === 400 && DEAD_TOKEN_REASONS.has(reason))) {
      const { error } = await admin.from('device_tokens').delete().eq('token', message.token)
      if (error) return { kind: 'failed', error: `removing a dead token failed: ${error.message}` }
      return { kind: 'removed' }
    }
    if (response.status === 403 && (reason === 'ExpiredProviderToken' || reason === 'InvalidProviderToken')) {
      forgetProviderToken(jwt)
    }
    return { kind: 'failed', error: `${response.status} ${reason || 'error'}` }
  } catch (e) {
    return { kind: 'failed', error: errorMessage(e) }
  }
}

// Runs `task` over `items` with at most `limit` in flight, keeping the input
// order. `task` must not throw.
async function mapWithConcurrency<T, R>(items: T[], limit: number, task: (item: T) => Promise<R>): Promise<R[]> {
  const results: R[] = new Array<R>(items.length)
  let next = 0
  async function worker(): Promise<void> {
    while (next < items.length) {
      const index = next++
      results[index] = await task(items[index])
    }
  }
  await Promise.all(Array.from({ length: Math.min(limit, items.length) }, () => worker()))
  return results
}

// ----------------------------------------------------------------------------
// Queue row bookkeeping
// ----------------------------------------------------------------------------

// True when the queue table has the delivered_tokens column (its key is then
// in the select('*') result, as an array).
function hasDeliveryTracking(row: QueueRow): boolean {
  return 'delivered_tokens' in row
}

function previouslyDelivered(row: QueueRow): string[] {
  return Array.isArray(row.delivered_tokens) ? row.delivered_tokens : []
}

// Settles the row after an attempt, then answers 200 with the tally (500 only
// when the queue row itself can't be updated):
//   - lastError null: every pending device was reached, or none was due: sent.
//   - otherwise, with delivery tracking: one more attempt, last_error, and
//     `delivered` (the tokens reached or removed this time) added to
//     delivered_tokens, so the retry goes only to the devices that failed.
//     Callers that reached no device pass none, and the column is left alone.
//   - otherwise, without it: a row that reached at least one device is marked
//     sent (with last_error), because a retry would alert every device again.
//     A row that reached nobody gets one more attempt and last_error.
// Never overwrites a row another invocation already marked sent.
async function settle(
  row: QueueRow,
  tally: Tally,
  lastError: string | null,
  delivered: string[] = [],
): Promise<Response> {
  const tracking = hasDeliveryTracking(row)
  let update: Record<string, unknown>
  if (lastError === null) {
    update = { sent_at: new Date().toISOString() }
  } else if (!tracking && tally.sent > 0) {
    update = { sent_at: new Date().toISOString(), last_error: truncate(lastError) }
  } else {
    update = { attempts: (row.attempts ?? 0) + 1, last_error: truncate(lastError) }
    if (tracking && delivered.length > 0) {
      update.delivered_tokens = [...new Set([...previouslyDelivered(row), ...delivered])]
    }
  }
  const { error } = await admin.from('notification_queue').update(update).eq('id', row.id).is('sent_at', null)
  if (error) {
    console.error('send-push: updating the queue row failed', row.id, error)
    return json({ error: GENERIC_ERROR }, 500)
  }
  return json(tally)
}

async function deliverQueueRow(row: QueueRow): Promise<Response> {
  // (3) Who gets what. Recipients are computed now, at send time.
  const { data: messageData, error: messagesError } = await admin.rpc('notification_messages', {
    queue_id: row.id,
  })
  if (messagesError) {
    console.error('send-push: notification_messages failed', row.id, row.kind, messagesError)
    const lastError = `notification_messages failed: ${messagesError.message}`
    return await settle(row, { sent: 0, removed: 0, failed: 0 }, lastError)
  }
  const messages = usableMessages(Array.isArray(messageData) ? (messageData as MessageRow[]) : [])
  // Devices an earlier attempt already reached are skipped: a retry goes only
  // to the ones that failed (and to devices registered since).
  const alreadyDelivered = new Set(previouslyDelivered(row))
  const pending = messages.filter((message) => !alreadyDelivered.has(message.token))
  if (pending.length === 0) return await settle(row, { sent: 0, removed: 0, failed: 0 }, null)

  // (4) Sign in to APNs.
  const nothingSent: Tally = { sent: 0, removed: 0, failed: pending.length }
  if (!APNS_KEY_P8 || !APNS_KEY_ID) {
    console.error('send-push: the APNS_KEY_P8 and APNS_KEY_ID secrets must be set', row.id, row.kind)
    return await settle(row, nothingSent, 'APNs is not configured (APNS_KEY_P8 / APNS_KEY_ID missing)')
  }
  let jwt: string
  try {
    jwt = await currentProviderToken()
  } catch (e) {
    console.error('send-push: signing the APNs provider token failed (check APNS_KEY_P8)', row.id, e)
    return await settle(row, nothingSent, `APNs key could not be used: ${errorMessage(e)}`)
  }

  // (5) Send, then settle the row.
  // outcomes[i] belongs to pending[i] (mapWithConcurrency keeps the order).
  const outcomes = await mapWithConcurrency(pending, SEND_CONCURRENCY, (message) => deliver(message, jwt, row.id))
  const tally: Tally = { sent: 0, removed: 0, failed: 0 }
  const errors: string[] = []
  const delivered: string[] = []
  for (const [index, outcome] of outcomes.entries()) {
    if (outcome.kind === 'sent') {
      tally.sent++
      delivered.push(pending[index].token)
    } else if (outcome.kind === 'removed') {
      tally.removed++
      delivered.push(pending[index].token)
    } else {
      tally.failed++
      errors.push(outcome.error)
    }
  }

  if (errors.length === 0) return await settle(row, tally, null)

  const summary = `${errors.length} of ${pending.length} failed: ${[...new Set(errors)].join('; ')}`
  console.error('send-push: some messages were not delivered', row.id, row.kind, summary)
  return await settle(row, tally, summary, delivered)
}

Deno.serve(async (req) => {
  try {
    if (req.method !== 'POST') return json({ error: GENERIC_ERROR }, 405)

    // (1) Only the database may call this: it sends the Vault secret.
    const provided = req.headers.get('x-push-secret') ?? ''
    if (provided === '') return json({ error: UNAUTHORIZED }, 401)
    const { data: matches, error: secretError } = await admin.rpc('push_secret_matches', { provided })
    if (secretError) {
      console.error('send-push: push_secret_matches failed', secretError)
      return json({ error: GENERIC_ERROR }, 500)
    }
    if (matches !== true) return json({ error: UNAUTHORIZED }, 401)

    // (2) The queue row.
    const queueId = await readQueueId(req)
    if (queueId === null) return json({ error: BAD_REQUEST }, 400)

    // select('*') rather than a column list: it includes delivered_tokens when
    // the table has that column, and still works (without per-device
    // retries; see settle) when it doesn't.
    const { data: rowData, error: rowError } = await admin
      .from('notification_queue')
      .select('*')
      .eq('id', queueId)
      .maybeSingle()
    if (rowError) {
      console.error('send-push: reading the queue row failed', queueId, rowError)
      return json({ error: GENERIC_ERROR }, 500)
    }
    const row = rowData as QueueRow | null
    if (!row) return json({ skipped: 'not found' })
    if (row.sent_at !== null) return json({ skipped: 'already sent' })

    return await deliverQueueRow(row)
  } catch (e) {
    console.error('send-push: unexpected failure', e)
    return json({ error: GENERIC_ERROR }, 500)
  }
})
