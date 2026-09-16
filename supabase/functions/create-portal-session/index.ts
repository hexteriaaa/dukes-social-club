// Supabase Edge Function: create-portal-session
//
// Returns a Stripe Customer Portal URL so a member can view invoices, update
// their payment method, or cancel their membership. Called by the app with the
// member's JWT.
//
// Deploy with "Verify JWT" = ON.
// Required secrets: STRIPE_SECRET_KEY. Optional: STRIPE_PORTAL_RETURN_URL.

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

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json' },
  })
}

Deno.serve(async (req) => {
  try {
    const authHeader = req.headers.get('Authorization')
    if (!authHeader) return json({ error: 'Missing authorization' }, 401)

    const userClient = createClient(SUPABASE_URL, ANON_KEY, {
      global: { headers: { Authorization: authHeader } },
    })
    const { data: { user }, error: userErr } = await userClient.auth.getUser()
    if (userErr || !user) return json({ error: 'Unauthorized' }, 401)

    const admin = createClient(SUPABASE_URL, SERVICE_ROLE_KEY)
    const { data: profile } = await admin
      .from('profiles')
      .select('stripe_customer_id')
      .eq('id', user.id)
      .single()

    const customerId = profile?.stripe_customer_id as string | null
    if (!customerId) return json({ error: 'No membership to manage' }, 400)

    const session = await stripe.billingPortal.sessions.create({
      customer: customerId,
      return_url: RETURN_URL,
    })

    return json({ url: session.url })
  } catch (e) {
    return json({ error: String((e as Error).message ?? e) }, 400)
  }
})
