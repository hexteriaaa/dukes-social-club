// Supabase Edge Function: membership-price
//
// Returns the membership price straight from Stripe (the STRIPE_PRICE_ID
// price), so the app never hardcodes an amount:
//   200 {"priceId":"price_...","unitAmount":1500,"currency":"usd","interval":"month","intervalCount":1}
// unitAmount is in the currency's smallest unit (cents for usd); currency is
// Stripe's lowercase ISO code. The answer is cached in memory for 5 minutes
// per function instance.
// Errors: {"error":"<member-presentable sentence>"} with 401 / 405 / 500 / 502
// (500 also when the price has no fixed unit amount or is not recurring).
//
// Accepts GET or POST (supabase-swift's functions.invoke sends POST).
//
// Deploy with "Verify JWT" = ON.
// Required secrets: STRIPE_SECRET_KEY, STRIPE_PRICE_ID.
// (SUPABASE_URL, SUPABASE_ANON_KEY are auto-provided.)

import Stripe from 'https://esm.sh/stripe@14.21.0?target=deno&no-check'
import { createClient } from 'https://esm.sh/@supabase/supabase-js@2'

const stripe = new Stripe(Deno.env.get('STRIPE_SECRET_KEY') as string, {
  apiVersion: '2024-06-20',
  httpClient: Stripe.createFetchHttpClient(),
})

const PRICE_ID = Deno.env.get('STRIPE_PRICE_ID') as string
const SUPABASE_URL = Deno.env.get('SUPABASE_URL') as string
const ANON_KEY = Deno.env.get('SUPABASE_ANON_KEY') as string

const GENERIC_ERROR = 'We couldn’t load the membership price. Please try again.'
const CACHE_TTL_MS = 5 * 60 * 1000

type MembershipPrice = {
  priceId: string
  unitAmount: number
  currency: string
  interval: string
  intervalCount: number
}

// Module-level cache: survives between requests on a warm instance.
let cached: { price: MembershipPrice; expiresAt: number } | null = null

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json' },
  })
}

// Checked with instanceof: the esm.sh build of the SDK is minified, so an
// error's `type` holds a mangled class name (e.g. "ke"), never "Stripe...".
function isStripeError(e: unknown): boolean {
  return e instanceof Stripe.errors.StripeError
}

// Returns null when the Stripe price can't be shown as a fixed recurring amount.
async function loadPrice(): Promise<MembershipPrice | null> {
  const now = Date.now()
  if (cached && cached.expiresAt > now) return cached.price

  const price = await stripe.prices.retrieve(PRICE_ID)
  if (price.unit_amount === null || !price.recurring) {
    console.error('membership-price: price has no unit_amount or is not recurring', price.id)
    return null
  }

  const result: MembershipPrice = {
    priceId: price.id,
    unitAmount: price.unit_amount,
    currency: price.currency,
    interval: price.recurring.interval,
    intervalCount: price.recurring.interval_count,
  }
  cached = { price: result, expiresAt: now + CACHE_TTL_MS }
  return result
}

Deno.serve(async (req) => {
  try {
    if (req.method !== 'GET' && req.method !== 'POST') {
      return json({ error: 'Something went wrong. Please try again.' }, 405)
    }

    const authHeader = req.headers.get('Authorization')
    if (!authHeader) return json({ error: 'Your session has expired. Please sign in again.' }, 401)

    const userClient = createClient(SUPABASE_URL, ANON_KEY, {
      global: { headers: { Authorization: authHeader } },
    })
    const { data: { user }, error: userErr } = await userClient.auth.getUser()
    if (userErr || !user) return json({ error: 'Your session has expired. Please sign in again.' }, 401)

    if (!PRICE_ID) {
      console.error('membership-price: STRIPE_PRICE_ID is not set')
      return json({ error: GENERIC_ERROR }, 500)
    }

    const price = await loadPrice()
    if (!price) return json({ error: GENERIC_ERROR }, 500)
    return json(price)
  } catch (e) {
    console.error('membership-price: unexpected failure', e)
    return json({ error: GENERIC_ERROR }, isStripeError(e) ? 502 : 500)
  }
})
