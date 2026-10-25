// Supabase Edge Function: delete-account
//
// Permanently deletes the calling member's account (Apple Guideline 5.1.1(v)).
// Replaces the delete_my_account() RPC, which could not stop Stripe billing.
// Order matters, and each step must succeed before the next runs:
//   0. Refuse when the caller is the club's only admin, so the club always
//      keeps someone who can approve members (nothing has changed yet).
//   1. Cancel every live Stripe subscription of the member's customer, so a
//      deleted member is never charged again. The Stripe customer itself is
//      kept: its invoices are retained for tax, as the privacy policy says.
//   2. Remove the member's files under "<uid>/" in the post-images and avatars
//      buckets.
//   3. Delete the auth user, which cascades to the profile and every row the
//      member owns.
//
// POST only. 200 {"deleted":true}.
// Errors: {"error":"<member-presentable sentence>"}: 401; 405; 409 when the
// caller is the only admin; 502 when Stripe billing could not be cancelled;
// 500 otherwise. On any error the account is NOT deleted and the member can
// simply try again.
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

// Privileged client: reads the profile, empties storage, deletes the auth user.
const admin = createClient(SUPABASE_URL, SERVICE_ROLE_KEY)

const MEMBER_BUCKETS = ['post-images', 'avatars']
const PAGE_SIZE = 100
const MAX_FOLDER_DEPTH = 5

const BILLING_ERROR =
  'We couldn’t cancel your membership billing, so your account was not deleted. Please try again.'
const STORAGE_ERROR = 'We couldn’t delete your photos, so your account was not deleted. Please try again.'
const GENERIC_ERROR = 'Something went wrong, so your account was not deleted. Please try again.'
const SOLE_ADMIN_ERROR =
  'You’re the club’s only admin. Make someone else an admin before deleting your account.'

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

// Paths of every object under `prefix` in `bucket` (prefix has no trailing
// slash). Storage lists one folder level at a time; entries without an id are
// sub-folders and are walked too.
async function listObjectPaths(bucket: string, prefix: string, depth = 0): Promise<string[]> {
  const paths: string[] = []
  for (let offset = 0; ; offset += PAGE_SIZE) {
    const { data, error } = await admin.storage
      .from(bucket)
      .list(prefix, { limit: PAGE_SIZE, offset, sortBy: { column: 'name', order: 'asc' } })
    if (error) throw new Error(`storage list ${bucket}/${prefix} failed: ${error.message}`)
    const page = data ?? []
    for (const item of page) {
      const path = `${prefix}/${item.name}`
      if (item.id) {
        paths.push(path)
      } else if (depth < MAX_FOLDER_DEPTH) {
        paths.push(...(await listObjectPaths(bucket, path, depth + 1)))
      }
    }
    if (page.length < PAGE_SIZE) break
  }
  return paths
}

async function removeMemberFiles(userId: string): Promise<void> {
  const folder = userId.toLowerCase()
  for (const bucket of MEMBER_BUCKETS) {
    const paths = await listObjectPaths(bucket, folder)
    for (let i = 0; i < paths.length; i += PAGE_SIZE) {
      const { error } = await admin.storage.from(bucket).remove(paths.slice(i, i + PAGE_SIZE))
      if (error) throw new Error(`storage remove in ${bucket} failed: ${error.message}`)
    }
  }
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

    const { data: profile, error: profileError } = await admin
      .from('profiles')
      .select('stripe_customer_id, is_admin')
      .eq('id', user.id)
      .maybeSingle()
    if (profileError) {
      console.error('delete-account: profile read failed', user.id, profileError)
      return json({ error: GENERIC_ERROR }, 500)
    }
    const caller = profile as { stripe_customer_id: string | null; is_admin: boolean | null } | null
    const customerId = caller?.stripe_customer_id ?? null

    // (b) The club must keep an admin: its only admin can't delete their account.
    if (caller?.is_admin === true) {
      const { count: otherAdmins, error: countError } = await admin
        .from('profiles')
        .select('id', { count: 'exact', head: true })
        .eq('is_admin', true)
        .neq('id', user.id)
      if (countError) {
        console.error('delete-account: counting admins failed', user.id, countError)
        return json({ error: GENERIC_ERROR }, 500)
      }
      if (!otherAdmins) return json({ error: SOLE_ADMIN_ERROR }, 409)
    }

    // (c) Stop all billing first. The Stripe customer is deliberately kept.
    if (customerId) {
      try {
        const subscriptions = await listAllSubscriptions(customerId)
        for (const sub of subscriptions) {
          if (!isEnded(sub.status)) await cancelSubscription(sub.id)
        }
      } catch (e) {
        console.error('delete-account: cancelling Stripe subscriptions failed', user.id, customerId, e)
        return json({ error: BILLING_ERROR }, 502)
      }
    }

    // (d) The member's own files.
    try {
      await removeMemberFiles(user.id)
    } catch (e) {
      console.error('delete-account: removing storage objects failed', user.id, e)
      return json({ error: STORAGE_ERROR }, 500)
    }

    // (e) Delete the auth user; the profile and every owned row cascade.
    const { error: deleteError } = await admin.auth.admin.deleteUser(user.id)
    if (deleteError) {
      console.error('delete-account: deleting the auth user failed', user.id, deleteError)
      return json({ error: GENERIC_ERROR }, 500)
    }

    return json({ deleted: true })
  } catch (e) {
    console.error('delete-account: unexpected failure', e)
    return json({ error: GENERIC_ERROR }, 500)
  }
})
