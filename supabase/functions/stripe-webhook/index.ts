// Supabase Edge Function: stripe-webhook
//
// Receives events from Stripe and updates the member's subscription status.
// When a subscription becomes active/trialing, membership_activated_at is set,
// which is what lets the member into the app.
//
// Deploy with "Verify JWT" = OFF (Stripe calls this without a Supabase JWT;
// the request is authenticated by the Stripe signature instead).
// Required secrets: STRIPE_SECRET_KEY, STRIPE_WEBHOOK_SECRET.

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

  try {
    switch (event.type) {
      case 'customer.subscription.created':
      case 'customer.subscription.updated': {
        const sub = event.data.object as Stripe.Subscription
        const active = sub.status === 'active' || sub.status === 'trialing'
        // deno-lint-ignore no-explicit-any
        const update: Record<string, any> = {
          subscription_status: sub.status,
          stripe_subscription_id: sub.id,
        }
        if (active) update.membership_activated_at = new Date().toISOString()
        await admin.from('profiles').update(update).eq('stripe_customer_id', sub.customer as string)
        break
      }
      case 'customer.subscription.deleted': {
        const sub = event.data.object as Stripe.Subscription
        await admin
          .from('profiles')
          .update({ subscription_status: 'canceled' })
          .eq('stripe_customer_id', sub.customer as string)
        break
      }
    }
  } catch (e) {
    return new Response(`Handler error: ${(e as Error).message}`, { status: 500 })
  }

  return new Response(JSON.stringify({ received: true }), {
    headers: { 'Content-Type': 'application/json' },
  })
})
