// Supabase Edge Function: stripe-webhook
//
// Receives events from Stripe and keeps the member's billing columns on
// public.profiles (stripe_subscription_id, subscription_status,
// subscription_cancel_at, and the legacy membership_activated_at mirror) in
// step with Stripe. For every customer.subscription.* and invoice.* event it
// re-reads the customer's subscriptions from Stripe and writes the member's
// CURRENT one (see reconcileMember below), so event order never matters and a
// payload's status is never trusted. Every other event type is acknowledged
// and ignored.
//
// Responses: 400 when the Stripe signature check fails; 500 on any Stripe API
// or database failure (so Stripe retries the event); otherwise 200
// {"received":true}, or {"received":true,"ignored":"<reason>"} for events that
// concern no member.
//
// Stripe Dashboard -> Webhooks: send at least customer.subscription.created,
// customer.subscription.updated, customer.subscription.deleted,
// customer.subscription.paused, customer.subscription.resumed, invoice.paid and
// invoice.payment_failed to this endpoint.
//
// Deploy with "Verify JWT" = OFF (Stripe calls this without a Supabase JWT;
// the request is authenticated by the Stripe signature instead).
// Required secrets: STRIPE_SECRET_KEY, STRIPE_WEBHOOK_SECRET.
// (SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY are auto-provided.)

import Stripe from 'https://esm.sh/stripe@14.21.0?target=deno&no-check'
import { createClient } from 'https://esm.sh/@supabase/supabase-js@2'

const stripe = new Stripe(Deno.env.get('STRIPE_SECRET_KEY') as string, {
  apiVersion: '2024-06-20',
  httpClient: Stripe.createFetchHttpClient(),
})
const cryptoProvider = Stripe.createSubtleCryptoProvider()
const WEBHOOK_SECRET = Deno.env.get('STRIPE_WEBHOOK_SECRET') as string

const admin = createClient(
  Deno.env.get('SUPABASE_URL') as string,
  Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') as string,
)

// Columns reconcileMember needs (MemberRow).
const MEMBER_COLUMNS = 'id, stripe_customer_id, membership_activated_at'

const UUID_PATTERN = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json' },
  })
}

function ignored(reason: string): Response {
  return json({ received: true, ignored: reason })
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

// data.object.customer is an id, an expanded (possibly deleted) customer
// object, or null (e.g. some invoices).
function customerIdOf(value: unknown): string | null {
  if (typeof value === 'string' && value !== '') return value
  if (typeof value === 'object' && value !== null) {
    const id = (value as { id?: unknown }).id
    if (typeof id === 'string' && id !== '') return id
  }
  return null
}

function isDeletedCustomer(customer: Stripe.Customer | Stripe.DeletedCustomer): customer is Stripe.DeletedCustomer {
  return (customer as Stripe.DeletedCustomer).deleted === true
}

// The member this customer belongs to: by the stored stripe_customer_id
// (indexed), else by the customer's metadata.supabase_user_id. A profile that
// already points at a DIFFERENT customer is not this customer's member.
// Returns a Response when the event concerns no member.
async function findMember(customerId: string): Promise<MemberRow | Response> {
  const { data: byCustomer, error: byCustomerError } = await admin
    .from('profiles')
    .select(MEMBER_COLUMNS)
    .eq('stripe_customer_id', customerId)
    .limit(1)
    .maybeSingle()
  if (byCustomerError) throw new Error(`profile lookup by customer failed: ${byCustomerError.message}`)
  if (byCustomer) return byCustomer as MemberRow

  let customer: Stripe.Customer | Stripe.DeletedCustomer
  try {
    customer = await stripe.customers.retrieve(customerId)
  } catch (e) {
    // A customer Stripe no longer knows can't belong to any member.
    if (isStripeResourceMissing(e)) return ignored('deleted customer')
    throw e
  }
  if (isDeletedCustomer(customer)) return ignored('deleted customer')

  const userId = customer.metadata?.supabase_user_id
  if (!userId || !UUID_PATTERN.test(userId)) return ignored('no member')

  const { data: byId, error: byIdError } = await admin
    .from('profiles')
    .select(MEMBER_COLUMNS)
    .eq('id', userId.toLowerCase())
    .maybeSingle()
  if (byIdError) throw new Error(`profile lookup by id failed: ${byIdError.message}`)
  if (!byId) return ignored('no member') // deleted account, or another Stripe product's customer

  const member = byId as MemberRow
  if (member.stripe_customer_id !== null && member.stripe_customer_id !== customerId) {
    return ignored('member uses a different customer')
  }
  // Normally stripe_customer_id is null here, and reconcileMember adopts this
  // customer in the same guarded write.
  return member
}

Deno.serve(async (req) => {
  const signature = req.headers.get('stripe-signature')
  const body = await req.text()

  let event: Stripe.Event
  try {
    event = await stripe.webhooks.constructEventAsync(
      body,
      signature as string,
      WEBHOOK_SECRET,
      undefined,
      cryptoProvider,
    )
  } catch (e) {
    return new Response(`Webhook signature verification failed: ${(e as Error).message}`, { status: 400 })
  }

  if (!event.type.startsWith('customer.subscription.') && !event.type.startsWith('invoice.')) {
    return ignored('event type')
  }

  try {
    const object = event.data.object as unknown as { customer?: unknown }
    const customerId = customerIdOf(object.customer)
    if (!customerId) return ignored('no customer')

    const member = await findMember(customerId)
    if (member instanceof Response) return member

    await reconcileMember(member, customerId)
    return json({ received: true })
  } catch (e) {
    console.error(`stripe-webhook: ${event.type} ${event.id} failed`, e)
    return json({ error: 'The webhook could not be processed. Stripe will retry it.' }, 500)
  }
})
