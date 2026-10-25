// Supabase Edge Function: create-subscription
//
// Called by the app (with the member's JWT) to start, resume or check a
// membership subscription. It never lets a member end up with two live
// subscriptions: it lists the customer's existing subscriptions first, refuses
// to create one when the member already has access, reuses an unpaid first
// invoice's PaymentIntent, and creates new subscriptions under an idempotency
// key so a double-tap converges on one subscription.
//
// Request body (optional JSON): {"mode": "create" | "sync"}. A missing body or
// a missing mode means "create" (build 8 sends no body).
//
// 200 responses always carry "status":
//   {"status":"requires_payment","clientSecret":"pi_..._secret_...","subscriptionId":"sub_..."}
//       clientSecret stays top-level so build 8 (which decodes it) still works.
//   {"status":"already_active","subscriptionStatus":"active"}  profile reconciled; app reloads it
//   {"status":"processing"}   a first payment is in flight; app shows a message and polls
//   {"status":"not_needed"}   admin or complimentary member
//   {"status":"none"}         sync mode only: nothing grants access or is in flight
// Errors: {"error":"<member-presentable sentence>"} with 401 / 403 / 409 / 500 / 502.
//
// "sync" never creates or cancels anything in Stripe: it re-reads the member's
// subscriptions and repairs the profile (e.g. after a missed webhook).
//
// Deploy with "Verify JWT" = ON (only signed-in members may call it).
// Required secrets: STRIPE_SECRET_KEY, STRIPE_PRICE_ID.
// (SUPABASE_URL, SUPABASE_ANON_KEY, SUPABASE_SERVICE_ROLE_KEY are auto-provided.)

import Stripe from 'https://esm.sh/stripe@14.21.0?target=deno&no-check'
import { createClient } from 'https://esm.sh/@supabase/supabase-js@2'

const stripe = new Stripe(Deno.env.get('STRIPE_SECRET_KEY') as string, {
  apiVersion: '2024-06-20',
  httpClient: Stripe.createFetchHttpClient(),
})

const PRICE_ID = Deno.env.get('STRIPE_PRICE_ID') as string
const SUPABASE_URL = Deno.env.get('SUPABASE_URL') as string
const ANON_KEY = Deno.env.get('SUPABASE_ANON_KEY') as string
const SERVICE_ROLE_KEY = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') as string

// Privileged client: reads the caller's profile and writes the billing columns.
const admin = createClient(SUPABASE_URL, SERVICE_ROLE_KEY)

const GENERIC_ERROR = 'We couldn’t start your membership payment. Please try again.'

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json' },
  })
}

// ============================================================================
// BEGIN RECONCILE. Keep in sync: this block is byte-identical in
// supabase/functions/stripe-webhook/index.ts and
// supabase/functions/create-subscription/index.ts. Change both together.
//
// reconcileMember re-reads the customer's subscriptions from Stripe (never
// trusting a status from an event payload), picks the member's CURRENT
// subscription and writes it to their profile. Re-deriving everything from
// Stripe makes event order irrelevant and stops a stale sibling subscription
// (incomplete_expired / deleted) from overwriting a paying member.
// ============================================================================

type MemberRow = {
  id: string
  stripe_customer_id: string | null
  membership_activated_at: string | null
}

// Stripe statuses that grant membership access. past_due is Stripe dunning
// (card retries); access ends when Stripe moves the sub to canceled or unpaid.
const ACCESS_STATUSES: ReadonlySet<string> = new Set(['active', 'trialing', 'past_due'])

// Lower rank = better candidate for the member's CURRENT subscription.
const STATUS_RANK: ReadonlyMap<string, number> = new Map([
  ['active', 0],
  ['trialing', 1],
  ['past_due', 2],
  ['incomplete', 3],
  ['unpaid', 4],
  ['paused', 5],
  ['canceled', 6],
  ['incomplete_expired', 7],
])

function statusRank(status: string): number {
  return STATUS_RANK.get(status) ?? 8
}

function isStripeResourceMissing(e: unknown): boolean {
  return typeof e === 'object' && e !== null && (e as { code?: unknown }).code === 'resource_missing'
}

// Subscriptions explicitly tagged for a different user are excluded; untagged
// ones (e.g. created in the Stripe Dashboard) count as the member's.
function isMemberSubscription(sub: Stripe.Subscription, profileId: string): boolean {
  const tagged = sub.metadata?.supabase_user_id
  return !tagged || tagged.toLowerCase() === profileId.toLowerCase()
}

// Best status rank wins; ties go to the newest subscription.
function pickCurrentSubscription(subs: Stripe.Subscription[]): Stripe.Subscription | null {
  let current: Stripe.Subscription | null = null
  for (const sub of subs) {
    if (current === null) {
      current = sub
      continue
    }
    const rank = statusRank(sub.status)
    const currentRank = statusRank(current.status)
    if (rank < currentRank || (rank === currentRank && sub.created > current.created)) current = sub
  }
  return current
}

// When the subscription is set to end, as an ISO timestamp (Stripe sends unix
// seconds): its cancel_at when a cancellation is scheduled, else the end of the
// current period when it cancels at period end. Null when it renews, or when
// there is no subscription.
function scheduledCancelAt(sub: Stripe.Subscription | null): string | null {
  if (sub === null) return null
  if (typeof sub.cancel_at === 'number') return new Date(sub.cancel_at * 1000).toISOString()
  if (sub.cancel_at_period_end && typeof sub.current_period_end === 'number') {
    return new Date(sub.current_period_end * 1000).toISOString()
  }
  return null
}

// Writes the member's CURRENT subscription to their profile and returns it.
// Throws on any Stripe or database failure so the caller answers 500 (and
// Stripe retries the webhook). If the profile has no customer id yet, this
// customer is adopted in the same write.
async function reconcileMember(profile: MemberRow, customerId: string): Promise<Stripe.Subscription | null> {
  let subscriptions: Stripe.Subscription[] = []
  try {
    const listed = await stripe.subscriptions.list({ customer: customerId, status: 'all', limit: 100 })
    subscriptions = listed.data
  } catch (e) {
    // The customer no longer exists in this Stripe account (deleted, or a
    // test-mode id after the live cutover), so there is no subscription.
    if (!isStripeResourceMissing(e)) throw e
  }

  const current = pickCurrentSubscription(subscriptions.filter((s) => isMemberSubscription(s, profile.id)))
  const hasAccess = current !== null && ACCESS_STATUSES.has(current.status)
  const adoptCustomer = profile.stripe_customer_id === null

  const update: Record<string, string | null> = {
    subscription_status: current?.status ?? null,
    stripe_subscription_id: current?.id ?? null,
    // When the current subscription stops renewing (the app's "cancels Nov 6").
    subscription_cancel_at: scheduledCancelAt(current),
    // LEGACY mirror kept only for already-installed build 8 clients, which
    // route on it. Nothing new gates on membership_activated_at.
    membership_activated_at: hasAccess ? (profile.membership_activated_at ?? new Date().toISOString()) : null,
  }
  if (adoptCustomer) update.stripe_customer_id = customerId

  // Only write while the profile still points at this customer (or at none,
  // when adopting it), so a concurrent customer change is never clobbered.
  const base = admin.from('profiles').update(update).eq('id', profile.id)
  const guarded = adoptCustomer ? base.is('stripe_customer_id', null) : base.eq('stripe_customer_id', customerId)
  const { data, error } = await guarded.select('id')
  if (error) throw new Error(`reconcileMember: profile update failed for ${profile.id}: ${error.message}`)
  if (!data || data.length === 0) {
    throw new Error(`reconcileMember: no profile ${profile.id} linked to customer ${customerId} was updated`)
  }
  return current
}

// END RECONCILE
// ============================================================================

type ProfileRow = MemberRow & {
  status: string | null
  accepted_guidelines_at: string | null
  is_admin: boolean | null
  membership_comped: boolean | null
  trial_ends_at: string | null
}

type Mode = 'create' | 'sync'

class RequestError extends Error {
  status: number
  constructor(status: number, message: string) {
    super(message)
    this.status = status
  }
}

// First-invoice PaymentIntent states the member can still complete in PaymentSheet.
const REUSABLE_PI_STATUSES: ReadonlySet<string> = new Set([
  'requires_payment_method',
  'requires_confirmation',
  'requires_action',
])
// First-invoice PaymentIntent states where money is moving or has moved.
const IN_FLIGHT_PI_STATUSES: ReadonlySet<string> = new Set(['processing', 'succeeded'])

// Reads {"mode": ...}. No body (build 8), a non-object body or a missing/null
// mode means "create". Unparseable JSON or an unknown mode is a 400.
async function readMode(req: Request): Promise<Mode> {
  let raw = ''
  try {
    raw = await req.text()
  } catch {
    raw = ''
  }
  if (raw.trim() === '') return 'create'

  let parsed: unknown
  try {
    parsed = JSON.parse(raw)
  } catch {
    throw new RequestError(400, 'Something went wrong. Please try again.')
  }
  if (typeof parsed !== 'object' || parsed === null || Array.isArray(parsed)) return 'create'

  const mode = (parsed as { mode?: unknown }).mode
  if (mode === undefined || mode === null || mode === 'create') return 'create'
  if (mode === 'sync') return 'sync'
  throw new RequestError(400, 'Something went wrong. Please try again.')
}

function paymentIntentOf(sub: Stripe.Subscription): Stripe.PaymentIntent | null {
  const invoice = sub.latest_invoice
  if (!invoice || typeof invoice === 'string') return null
  const paymentIntent = invoice.payment_intent
  if (!paymentIntent || typeof paymentIntent === 'string') return null
  return paymentIntent
}

function isOnMembershipPrice(sub: Stripe.Subscription): boolean {
  const items = sub.items.data
  return items.length > 0 && items.every((item) => item.price.id === PRICE_ID)
}

function isDeletedCustomer(customer: Stripe.Customer | Stripe.DeletedCustomer): customer is Stripe.DeletedCustomer {
  return (customer as Stripe.DeletedCustomer).deleted === true
}

// Cancels a subscription. One that no longer exists, or that already ended
// (e.g. a concurrent double-tap request cancelled it first), needs nothing.
async function cancelSubscription(subscriptionId: string): Promise<void> {
  try {
    await stripe.subscriptions.cancel(subscriptionId)
  } catch (e) {
    if (isStripeResourceMissing(e)) return
    const latest = await stripe.subscriptions.retrieve(subscriptionId)
    if (latest.status === 'canceled' || latest.status === 'incomplete_expired') return
    throw e
  }
}

async function sha256Hex(text: string): Promise<string> {
  const digest = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(text))
  return Array.from(new Uint8Array(digest), (byte) => byte.toString(16).padStart(2, '0')).join('')
}

// Checked with instanceof: the esm.sh build of the SDK is minified, so an
// error's `type` holds a mangled class name (e.g. "ke"), never "Stripe...".
function isStripeError(e: unknown): boolean {
  return e instanceof Stripe.errors.StripeError
}

function stripeStatusCode(e: unknown): number | undefined {
  const code = typeof e === 'object' && e !== null ? (e as { statusCode?: unknown }).statusCode : undefined
  return typeof code === 'number' ? code : undefined
}

// Stripe's own error type string from the API response (e.g. "idempotency_error").
function stripeRawType(e: unknown): string | undefined {
  const rawType = typeof e === 'object' && e !== null ? (e as { rawType?: unknown }).rawType : undefined
  return typeof rawType === 'string' ? rawType : undefined
}

// Lists the customer's subscriptions (all, or only incomplete ones) with each
// latest invoice's PaymentIntent expanded. Callers filter to the member's own.
async function listSubscriptionsWithPaymentIntents(
  customerId: string,
  status: 'all' | 'incomplete',
): Promise<Stripe.Subscription[]> {
  const listed = await stripe.subscriptions.list({
    customer: customerId,
    status,
    limit: 100,
    expand: ['data.latest_invoice.payment_intent'],
  })
  return listed.data
}

// ---------------------------------------------------------------------------
// sync mode: reconcile only; never creates or cancels anything in Stripe.
// ---------------------------------------------------------------------------
async function syncMembership(profile: ProfileRow): Promise<Response> {
  const customerId = profile.stripe_customer_id
  if (!customerId) return json({ status: 'none' })

  // A stored customer that no longer exists (resource_missing) reconciles to
  // "no subscription", which maps to "none" below.
  const current = await reconcileMember(profile, customerId)
  if (current === null) return json({ status: 'none' })

  if (ACCESS_STATUSES.has(current.status)) {
    return json({ status: 'already_active', subscriptionStatus: current.status })
  }

  if (current.status === 'incomplete') {
    const incomplete = (await listSubscriptionsWithPaymentIntents(customerId, 'incomplete'))
      .filter((sub) => isMemberSubscription(sub, profile.id))
    const inFlight = incomplete.some((sub) => {
      const paymentIntent = paymentIntentOf(sub)
      return paymentIntent !== null && IN_FLIGHT_PI_STATUSES.has(paymentIntent.status)
    })
    if (inFlight) return json({ status: 'processing' })
  }

  return json({ status: 'none' })
}

// ---------------------------------------------------------------------------
// create mode
// ---------------------------------------------------------------------------
async function createMembership(profile: ProfileRow, userId: string, email: string | undefined): Promise<Response> {
  if (!PRICE_ID) {
    console.error('create-subscription: STRIPE_PRICE_ID is not set')
    return json({ error: GENERIC_ERROR }, 500)
  }

  // (4) Ensure a Stripe customer. A stored id that Stripe no longer knows
  // (deleted, or a test-mode id after the live cutover) counts as none.
  let customerId: string | null = profile.stripe_customer_id
  let staleCustomerId: string | null = null
  if (customerId) {
    try {
      const existing = await stripe.customers.retrieve(customerId)
      if (isDeletedCustomer(existing)) {
        staleCustomerId = customerId
        customerId = null
      }
    } catch (e) {
      if (!isStripeResourceMissing(e)) throw e
      staleCustomerId = customerId
      customerId = null
    }
  }

  if (!customerId) {
    const customer = await stripe.customers.create(
      { email, metadata: { supabase_user_id: userId } },
      { idempotencyKey: `customer:${userId}:${staleCustomerId ?? 'none'}` },
    )

    // Store it before any subscription exists, so the webhook can always find
    // the member. Billing fields that belonged to a stale customer are cleared.
    const write: Record<string, string | null> = { stripe_customer_id: customer.id }
    if (staleCustomerId) {
      write.stripe_subscription_id = null
      write.subscription_status = null
      write.membership_activated_at = null
    }
    const { data: written, error: writeError } = await admin
      .from('profiles')
      .update(write)
      .eq('id', userId)
      .select('id')
    if (writeError || !written || written.length === 0) {
      console.error('create-subscription: storing the customer id failed', userId, customer.id, writeError)
      return json({ error: GENERIC_ERROR }, 500)
    }

    customerId = customer.id
    profile.stripe_customer_id = customer.id
    if (staleCustomerId) profile.membership_activated_at = null
  }

  // (5) Every subscription of the customer, with first-invoice PaymentIntents.
  const allSubscriptions = await listSubscriptionsWithPaymentIntents(customerId, 'all')
  const mine = allSubscriptions.filter((sub) => isMemberSubscription(sub, profile.id))

  // (6) Already paying (or in dunning): never create another subscription.
  const accessSub = mine.find((sub) => ACCESS_STATUSES.has(sub.status))
  if (accessSub) {
    const current = await reconcileMember(profile, customerId)
    const subscriptionStatus = current !== null && ACCESS_STATUSES.has(current.status) ? current.status : accessSub.status
    return json({ status: 'already_active', subscriptionStatus })
  }

  // (7) Unfinished first payments, newest first.
  const incomplete = mine
    .filter((sub) => sub.status === 'incomplete')
    .sort((a, b) => b.created - a.created)

  // Money already moving on any of them: report it, never start a second one.
  const inFlight = incomplete.some((sub) => {
    const paymentIntent = paymentIntentOf(sub)
    return paymentIntent !== null && IN_FLIGHT_PI_STATUSES.has(paymentIntent.status)
  })
  if (inFlight) {
    await reconcileMember(profile, customerId)
    return json({ status: 'processing' })
  }

  // (8) unpaid / paused subscriptions would linger and could bill later. Done
  // before the reuse check so they are retired on every path that ends in a
  // payment.
  for (const sub of mine) {
    if (sub.status === 'unpaid' || sub.status === 'paused') await cancelSubscription(sub.id)
  }

  for (const sub of incomplete) {
    const paymentIntent = paymentIntentOf(sub)
    if (
      paymentIntent !== null &&
      REUSABLE_PI_STATUSES.has(paymentIntent.status) &&
      paymentIntent.client_secret &&
      isOnMembershipPrice(sub)
    ) {
      return json({ status: 'requires_payment', clientSecret: paymentIntent.client_secret, subscriptionId: sub.id })
    }
    // PaymentIntent missing or canceled, or an old price: retire it.
    await cancelSubscription(sub.id)
  }

  // (9) Create. The key covers every parameter that can vary (user, customer,
  // price) plus every subscription id listed above, so concurrent double-taps
  // converge on one subscription while a later legitimate retry (after a new
  // subscription exists, or on a replacement customer) gets a new key. Stripe
  // rejects a key reused with different parameters for 24 hours.
  const listedIds = allSubscriptions.map((sub) => sub.id).sort()
  const listedHash = listedIds.length > 0 ? await sha256Hex(listedIds.join(',')) : 'none'
  const subscription = await stripe.subscriptions.create(
    {
      customer: customerId,
      items: [{ price: PRICE_ID }],
      payment_behavior: 'default_incomplete',
      payment_settings: { save_default_payment_method: 'on_subscription' },
      expand: ['latest_invoice.payment_intent'],
      metadata: { supabase_user_id: userId },
    },
    { idempotencyKey: `subscription:${userId}:${customerId}:${PRICE_ID}:${listedHash}` },
  )

  // (10)
  const clientSecret = paymentIntentOf(subscription)?.client_secret
  if (!clientSecret) {
    console.error('create-subscription: new subscription has no PaymentIntent client secret', subscription.id)
    return json({ error: GENERIC_ERROR }, 500)
  }
  return json({ status: 'requires_payment', clientSecret, subscriptionId: subscription.id })
}

Deno.serve(async (req) => {
  try {
    // (1) Identify the caller from their JWT.
    const authHeader = req.headers.get('Authorization')
    if (!authHeader) return json({ error: 'Your session has expired. Please sign in again.' }, 401)

    const userClient = createClient(SUPABASE_URL, ANON_KEY, {
      global: { headers: { Authorization: authHeader } },
    })
    const { data: { user }, error: userErr } = await userClient.auth.getUser()
    if (userErr || !user) return json({ error: 'Your session has expired. Please sign in again.' }, 401)

    const mode = await readMode(req)

    const { data: profileData, error: profileError } = await admin
      .from('profiles')
      .select(
        'id, status, accepted_guidelines_at, is_admin, membership_comped, trial_ends_at, stripe_customer_id, membership_activated_at',
      )
      .eq('id', user.id)
      .maybeSingle()
    if (profileError) {
      console.error('create-subscription: profile read failed', user.id, profileError)
      return json({ error: GENERIC_ERROR }, 500)
    }
    const profile = profileData as ProfileRow | null

    // (2) Only approved members who accepted the guidelines may subscribe.
    if (!profile || profile.status !== 'approved' || !profile.accepted_guidelines_at) {
      return json({ error: 'Your membership hasn’t been approved yet.' }, 403)
    }

    // (3) Admins and complimentary members never pay.
    if (profile.is_admin === true || profile.membership_comped === true) {
      return json({ status: 'not_needed' })
    }

    if (mode === 'sync') return await syncMembership(profile)
    return await createMembership(profile, user.id, user.email ?? undefined)
  } catch (e) {
    if (e instanceof RequestError) return json({ error: e.message }, e.status)
    if (isStripeError(e) && stripeStatusCode(e) === 409) {
      // An identical idempotent request (e.g. a double-tap) is still running.
      return json({ error: 'Please try again in a moment.' }, 409)
    }
    if (isStripeError(e) && stripeRawType(e) === 'idempotency_error') {
      // An idempotency key was reused with different parameters.
      console.error('create-subscription: Stripe idempotency_error (idempotency key reused with different parameters)', e)
      return json({ error: GENERIC_ERROR }, 502)
    }
    console.error('create-subscription: unexpected failure', e)
    return json({ error: GENERIC_ERROR }, isStripeError(e) ? 502 : 500)
  }
})
