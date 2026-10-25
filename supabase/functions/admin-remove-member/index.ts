// Supabase Edge Function: admin-remove-member
//
// Lets an admin remove a member from the club (a member's profile -> admin
// menu -> Remove Member). Order matters, and each step must succeed before the
// next runs:
//   1. Cancel every live Stripe subscription of the member's customer, so a
//      removed member is never charged again. The Stripe customer itself is
//      kept, with its invoices.
//   2. With the service role, set the member's status to 'rejected' and end
//      any complimentary membership or free trial (membership_comped = false,
//      trial_ends_at = null). Their access ends at once and their posts leave
//      the feed (it only shows approved authors). Nothing is deleted, so the
//      member can be approved again later.
// The profiles_before_update trigger lets the service role (auth.uid() is
// null) change status; it only assigns a member number on approval.
//
// POST {"memberId":"<uuid>"}. 200 {"removed":true}.
// Errors: {"error":"<member-presentable sentence>"}: 400 for a malformed
// request or the admin's own account; 401; 403 when the caller isn't an admin
// or the member is an admin; 404 when the member no longer exists; 405; 502
// when Stripe billing could not be cancelled; 500 otherwise. On any error the
// member is NOT removed and the admin can simply try again.
//
// Deploy with "Verify JWT" = ON.
// Required secrets: STRIPE_SECRET_KEY.
// (SUPABASE_URL, SUPABASE_ANON_KEY, SUPABASE_SERVICE_ROLE_KEY are auto-provided.)

import Stripe from 'https://esm.sh/stripe@14.21.0?target=deno&no-check'
import { createClient } from 'https://esm.sh/@supabase/supabase-js@2'

const stripe = new Stripe(Deno.env.get('STRIPE_SECRET_KEY') as string, {
  apiVersion: '2024-06-20',
  httpClient: Stripe.createFetchHttpClient(),
})

const SUPABASE_URL = Deno.env.get('SUPABASE_URL') as string
const ANON_KEY = Deno.env.get('SUPABASE_ANON_KEY') as string
const SERVICE_ROLE_KEY = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') as string

// Privileged client: reads both profiles, then updates the member's.
const admin = createClient(SUPABASE_URL, SERVICE_ROLE_KEY)

const UUID_PATTERN = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i

const BILLING_ERROR =
  'We couldn’t cancel this member’s billing, so they were not removed. Please try again.'
const GENERIC_ERROR = 'Something went wrong, so this member was not removed. Please try again.'

type MemberRow = {
  id: string
  is_admin: boolean | null
  stripe_customer_id: string | null
}

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json' },
  })
}

function isStripeResourceMissing(e: unknown): boolean {
  return typeof e === 'object' && e !== null && (e as { code?: unknown }).code === 'resource_missing'
}

// Subscriptions in these states can never charge again.
function isEnded(status: string): boolean {
  return status === 'canceled' || status === 'incomplete_expired'
}

// Every subscription of the customer, following Stripe's pagination. A
// customer Stripe no longer knows has none.
async function listAllSubscriptions(customerId: string): Promise<Stripe.Subscription[]> {
  const all: Stripe.Subscription[] = []
  let startingAfter: string | undefined
  try {
    for (;;) {
      const page = await stripe.subscriptions.list({
        customer: customerId,
        status: 'all',
        limit: 100,
        ...(startingAfter ? { starting_after: startingAfter } : {}),
      })
      all.push(...page.data)
      if (!page.has_more || page.data.length === 0) break
      startingAfter = page.data[page.data.length - 1].id
    }
  } catch (e) {
    if (isStripeResourceMissing(e)) return []
    throw e
  }
  return all
}

// Cancels immediately. One that no longer exists, or that already ended
// (e.g. cancelled concurrently), needs nothing.
async function cancelSubscription(subscriptionId: string): Promise<void> {
  try {
    await stripe.subscriptions.cancel(subscriptionId)
  } catch (e) {
    if (isStripeResourceMissing(e)) return
    const latest = await stripe.subscriptions.retrieve(subscriptionId)
    if (isEnded(latest.status)) return
    throw e
  }
}

// Reads {"memberId": "<uuid>"}. Returns the id in lowercase (Swift's
// uuidString is uppercase), or null when the body doesn't carry one.
async function readMemberId(req: Request): Promise<string | null> {
  let parsed: unknown
  try {
    parsed = JSON.parse(await req.text())
  } catch {
    return null
  }
  if (typeof parsed !== 'object' || parsed === null || Array.isArray(parsed)) return null
  const memberId = (parsed as { memberId?: unknown }).memberId
  if (typeof memberId !== 'string' || !UUID_PATTERN.test(memberId)) return null
  return memberId.toLowerCase()
}

Deno.serve(async (req) => {
  try {
    if (req.method !== 'POST') return json({ error: 'Something went wrong. Please try again.' }, 405)

    // (a) Identify the caller from their JWT.
    const authHeader = req.headers.get('Authorization')
    if (!authHeader) return json({ error: 'Your session has expired. Please sign in again.' }, 401)

    const userClient = createClient(SUPABASE_URL, ANON_KEY, {
      global: { headers: { Authorization: authHeader } },
    })
    const { data: { user }, error: userErr } = await userClient.auth.getUser()
    if (userErr || !user) return json({ error: 'Your session has expired. Please sign in again.' }, 401)

    // (b) Only admins may remove members.
    const { data: callerData, error: callerError } = await admin
      .from('profiles')
      .select('is_admin')
      .eq('id', user.id)
      .maybeSingle()
    if (callerError) {
      console.error('admin-remove-member: caller profile read failed', user.id, callerError)
      return json({ error: GENERIC_ERROR }, 500)
    }
    if ((callerData as { is_admin: boolean | null } | null)?.is_admin !== true) {
      return json({ error: 'Only admins can remove members.' }, 403)
    }

    // (c) The member: someone else, who still exists and isn't an admin.
    const memberId = await readMemberId(req)
    if (!memberId) return json({ error: 'Something went wrong. Please try again.' }, 400)
    if (memberId === user.id.toLowerCase()) {
      return json({ error: 'You can’t remove yourself from the club.' }, 400)
    }

    const { data: memberData, error: memberError } = await admin
      .from('profiles')
      .select('id, is_admin, stripe_customer_id')
      .eq('id', memberId)
      .maybeSingle()
    if (memberError) {
      console.error('admin-remove-member: member profile read failed', memberId, memberError)
      return json({ error: GENERIC_ERROR }, 500)
    }
    const member = memberData as MemberRow | null
    if (!member) {
      return json({ error: 'We couldn’t find this member. They may have deleted their account.' }, 404)
    }
    if (member.is_admin === true) return json({ error: 'You can’t remove another admin.' }, 403)

    // (d) Stop all billing first. The Stripe customer is deliberately kept.
    const customerId = member.stripe_customer_id
    if (customerId) {
      try {
        const subscriptions = await listAllSubscriptions(customerId)
        for (const sub of subscriptions) {
          if (!isEnded(sub.status)) await cancelSubscription(sub.id)
        }
      } catch (e) {
        console.error('admin-remove-member: cancelling Stripe subscriptions failed', member.id, customerId, e)
        return json({ error: BILLING_ERROR }, 502)
      }
    }

    // (e) Remove them. The is_admin filter re-checks the rule in the same write.
    const { data: removed, error: removeError } = await admin
      .from('profiles')
      .update({ status: 'rejected', membership_comped: false, trial_ends_at: null })
      .eq('id', member.id)
      .eq('is_admin', false)
      .select('id')
    if (removeError || !removed || removed.length === 0) {
      console.error('admin-remove-member: updating the profile failed', member.id, removeError)
      return json({ error: GENERIC_ERROR }, 500)
    }

    return json({ removed: true })
  } catch (e) {
    console.error('admin-remove-member: unexpected failure', e)
    return json({ error: GENERIC_ERROR }, 500)
  }
})
