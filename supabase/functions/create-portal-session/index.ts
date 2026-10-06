// Supabase Edge Function: create-portal-session
//
// Returns a Stripe Customer Portal URL so a member can view invoices, update
// their payment method, or cancel their membership. Called by the app with the
// member's JWT.
//
// 200 {"url": "https://billing.stripe.com/..."}
// 400 {"error": "There’s no membership billing to manage yet."} when the member
//     has no Stripe customer, or the stored one no longer exists in Stripe
//     (e.g. a test-mode id after the live cutover).
// 401 / 500 {"error": "<member-presentable sentence>"} otherwise.
//
// Deploy with "Verify JWT" = ON.
// Required secrets: STRIPE_SECRET_KEY. Optional: STRIPE_PORTAL_RETURN_URL.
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
const RETURN_URL = Deno.env.get('STRIPE_PORTAL_RETURN_URL') ?? 'https://www.dukessocialclub.com'

const NO_BILLING = 'There’s no membership billing to manage yet.'
const GENERIC_ERROR = 'We couldn’t open membership billing. Please try again.'

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json' },
  })
}

function isStripeResourceMissing(e: unknown): boolean {
  return typeof e === 'object' && e !== null && (e as { code?: unknown }).code === 'resource_missing'
}

Deno.serve(async (req) => {
  try {
    const authHeader = req.headers.get('Authorization')
    if (!authHeader) return json({ error: 'Your session has expired. Please sign in again.' }, 401)

    const userClient = createClient(SUPABASE_URL, ANON_KEY, {
      global: { headers: { Authorization: authHeader } },
    })
    const { data: { user }, error: userErr } = await userClient.auth.getUser()
    if (userErr || !user) return json({ error: 'Your session has expired. Please sign in again.' }, 401)

    const admin = createClient(SUPABASE_URL, SERVICE_ROLE_KEY)
    const { data: profile, error: profileError } = await admin
      .from('profiles')
      .select('stripe_customer_id')
      .eq('id', user.id)
      .maybeSingle()
    if (profileError) {
      console.error('create-portal-session: profile read failed', user.id, profileError)
      return json({ error: GENERIC_ERROR }, 500)
    }

    const customerId = (profile as { stripe_customer_id: string | null } | null)?.stripe_customer_id ?? null
    if (!customerId) return json({ error: NO_BILLING }, 400)

    let url: string
    try {
      const session = await stripe.billingPortal.sessions.create({
        customer: customerId,
        return_url: RETURN_URL,
      })
      url = session.url
    } catch (e) {
      if (isStripeResourceMissing(e)) return json({ error: NO_BILLING }, 400)
      throw e
    }

    return json({ url })
  } catch (e) {
    console.error('create-portal-session: unexpected failure', e)
    return json({ error: GENERIC_ERROR }, 500)
  }
})
