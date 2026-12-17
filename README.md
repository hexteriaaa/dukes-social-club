# Dukes Social Club

The iPhone app for **Dukes Social Club**, a private members' club. Members apply, get approved, pay their dues, and then use the app for events, perks, the member feed and their digital membership card.

**[Download on the App Store](https://apps.apple.com/app/id6808289947)**

<p align="center">
  <img src="assets/app-store/screenshots/01-events.png" width="200" alt="Events">
  <img src="assets/app-store/screenshots/02-card.png" width="200" alt="Membership card">
  <img src="assets/app-store/screenshots/03-perk.png" width="200" alt="Partner perk">
  <img src="assets/app-store/screenshots/04-event.png" width="200" alt="Event detail">
</p>

Designed, built and shipped by **Alexander Olivier** as a client project: the iOS app, the backend, payments and App Store release. The source is published with the club's permission (see [License](#license)).

## Features

**For members**
- **Joining:** sign up, wait on the waitlist until an admin approves you, accept the community guidelines, then pay membership dues in the app (Stripe).
- **Digital membership card** with a QR code, shown at partner venues.
- **Events:** RSVPs with capacity limits ("3 spots left", "Full"), a waitlist that promotes people automatically when a spot opens, attendee lists, and photo albums for past events.
- **Member feed:** posts with photos, replies, likes, reporting and blocking.
- **Member directory**, partner perks, club photo gallery and announcements.
- **Push notifications** for new events, announcements, feed posts, replies, event-day reminders and waitlist spots, with per-member settings.
- **Self-service account:** edit profile, manage or cancel the membership (Stripe customer portal), and delete the account from inside the app.

**For club admins (in the same app)**
- Approve or decline applicants and give out complimentary memberships, free trials and member numbers.
- Create and edit events, partners, announcements and gallery photos.
- Review reported posts and remove members.

## Tech stack

| Layer | What it uses |
| --- | --- |
| iOS app | Swift, SwiftUI, Swift Concurrency, Observation (`@Observable` view models), iOS 17+ |
| Libraries | [supabase-swift](https://github.com/supabase/supabase-swift) (auth, database, storage), [Stripe iOS](https://github.com/stripe/stripe-ios) PaymentSheet |
| Backend | Supabase: Postgres with row-level security, SQL functions and triggers, Storage |
| Server code | Supabase Edge Functions (TypeScript / Deno) |
| Payments | Stripe Billing subscriptions, webhooks, customer portal |
| Notifications | Apple Push Notification service (APNs), with a queue driven by `pg_net` and `pg_cron` |

## How it works

- **Security lives in the database.** Every table has row-level security, so the server enforces who can see or change what, not the app. Members can't make themselves approved, an admin, complimentary or paid, even if they call the API directly. Privileged actions go through narrowly scoped `SECURITY DEFINER` functions.
- **Billing is driven by Stripe.** The app starts a subscription through an Edge Function and collects payment with PaymentSheet. A Stripe webhook records the result on the member's profile, and if the webhook is slow a sync call reads the subscription from Stripe directly. Complimentary and trial memberships work the same way for the rest of the app.
- **Push notifications go through a queue.** Database triggers add each notification to a queue table. `pg_net` calls the `send-push` Edge Function, which works out the recipients and the wording in SQL and sends to APNs. `pg_cron` retries anything unsent and sends the daily event and trial reminders. Recipient rules respect each member's notification settings and blocks, and new-post notifications are throttled per author.
- **Built to pass App Store review.** Posts can be reported and authors blocked, members accept community guidelines before joining, accounts can be deleted from inside the app, and the app ships a privacy manifest.

## Project structure

```
Dukes/                  iOS app
  Views/                SwiftUI screens, grouped by feature (Events, Feed, Card, Admin, ...)
  ViewModels/           @Observable view models
  Models/               Codable models matching the database
  Services/             Supabase, Stripe and push clients
  DesignSystem/         Colors, type and shared components
supabase/
  migrations/           Postgres schema, RLS policies, functions and cron jobs (0001–0019)
  functions/            Edge Functions: Stripe subscription, webhook and portal, push sender,
                        account deletion, member removal
```

## Running it locally

1. Copy `Secrets.example.swift` to `Dukes/Config/Secrets.swift` and fill in your own Supabase project URL, publishable key and Stripe publishable key. The real file is gitignored.
2. Apply the files in `supabase/migrations` in order to a new Supabase project, deploy the functions in `supabase/functions`, and set their secrets (Stripe secret key and webhook secret, APNs key).
3. Open `Dukes.xcodeproj` in Xcode and run.

## License

Copyright © 2026. All rights reserved. This code is published with the permission of Dukes Social Club as a portfolio project. No license is granted to copy, modify or distribute it.
