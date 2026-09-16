// Supabase Edge Function: create-subscription
//
// Called by the app (with the member's JWT). Creates/reuses a Stripe customer,
// starts a subscription in `default_incomplete` mode, and returns the first
// invoice's PaymentIntent client secret for the app's PaymentSheet to confirm.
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

    // Identify the caller from their JWT.
    const userClient = createClient(SUPABASE_URL, ANON_KEY, {
      global: { headers: { Authorization: authHeader } },
    })
    const { data: { user }, error: userErr } = await userClient.auth.getUser()
    if (userErr || !user) return json({ error: 'Unauthorized' }, 401)

    // Privileged client to store the Stripe customer id on the member's profile.
    const admin = createClient(SUPABASE_URL, SERVICE_ROLE_KEY)
    const { data: profile } = await admin
      .from('profiles')
      .select('stripe_customer_id')
      .eq('id', user.id)
      .single()

    let customerId = profile?.stripe_customer_id as string | null
    if (!customerId) {
      const customer = await stripe.customers.create({
        email: user.email ?? undefined,
        metadata: { supabase_user_id: user.id },
      })
      customerId = customer.id
      await admin.from('profiles').update({ stripe_customer_id: customerId }).eq('id', user.id)
    }

    const subscription = await stripe.subscriptions.create({
      customer: customerId,
      items: [{ price: PRICE_ID }],
      payment_behavior: 'default_incomplete',
      payment_settings: { save_default_payment_method: 'on_subscription' },
      expand: ['latest_invoice.payment_intent'],
      metadata: { supabase_user_id: user.id },
    })

    // deno-lint-ignore no-explicit-any
    const invoice = subscription.latest_invoice as any
    const clientSecret: string | undefined = invoice?.payment_intent?.client_secret
    if (!clientSecret) return json({ error: 'Could not initialize payment' }, 500)

    return json({ clientSecret, subscriptionId: subscription.id })
  } catch (e) {
    return json({ error: String((e as Error).message ?? e) }, 400)
  }
})
