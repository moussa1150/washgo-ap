# Hello World

A new Flutter project created with FlutLab - https://flutlab.io

## WashGo backend setup

The app's PIN reset and administrator operations require Supabase Edge
Functions and database changes.

The migration `supabase/migrations/20261224000005_washgo_order_stages_loyalty.sql`
adds stage timestamps, uses the existing `car_washes.loyalty_target` setting,
and adds server-side loyalty redemption. It was applied to the verified WashGo
production schema after read-only schema validation and a transactional
rollback dry-run. A transaction-only smoke test verified stage timestamps,
reward redemption, completion awards, and rejection refunds. Compare its
triggers, grants, and RLS policies with any other target project's schema
before applying it there.

1. Configure Supabase Phone Auth with an SMS provider before using customer
   registration. The app now asks Supabase to send and verify the SMS code; it
   no longer creates or displays a verification code on the device.
2. Do not apply the SQL files under `supabase/drafts/unverified/` yet. The
   repository has no source schema or current RLS/Storage policy definitions;
   those SQL proposals make assumptions about existing tables and columns.
   Validate them against a non-production schema first and prepare tenant-
   scoped RLS policies before deployment.
3. Configure the Edge Function secrets `TELEGRAM_BOT_TOKEN`,
   `WASHGO_ADMIN_CHAT_ID`, `PIN_RESET_PEPPER`, and `PIN_PEPPER`. Supabase
   supplies `SUPABASE_URL` and `SUPABASE_SERVICE_ROLE_KEY` to deployed
   functions. Never put these values in Flutter or source control. Keep
   `PIN_PEPPER` in secure backup; changing it invalidates existing PIN hashes.
4. After the administrator-role schema has been validated and applied to a
   non-production project, create an administrator through Supabase Auth and
   grant the role using that Auth user's UUID. Do not attempt this while the
   table definition remains an unverified draft.
5. After the schema and RLS migrations have been reviewed and applied to a
   non-production project, deploy `authenticate-pin`, `register-customer`,
   `register-wash`, `request-pin-reset`, `verify-pin-reset`,
   `change-owner-pins`, and `admin-console` using the Supabase CLI.

Existing PIN values are upgraded to PBKDF2 hashes on successful login, then
cleared from their legacy columns. New registration, PIN changes, and PIN
resets write hashes directly. Protect the Edge Function secrets and review the
login/reset limits before deployment.

The Telegram bot credential was present in the old Flutter source. It has been
removed from the client, but was not revoked or rotated. Treat it as exposed
and rotate it through Telegram after the account owner approves. Do not deploy
the reset functions with the exposed credential.

The repository does not include the existing database schema or its current
RLS/Storage policies. The files under `supabase/drafts/unverified/` are
proposals based on application references, not verified migrations, and do
not secure existing application tables. Supply the schema, constraints,
current policies, Storage bucket policies, and Auth-to-customer/owner/staff
identity mapping before generating deployable RLS migrations. Until those
policies are validated, the app is not ready for production.

Android release builds are no longer signed with the debug key. Provide
`WASHGO_RELEASE_KEYSTORE`, `WASHGO_RELEASE_KEY_ALIAS`,
`WASHGO_RELEASE_STORE_PASSWORD`, and `WASHGO_RELEASE_KEY_PASSWORD` through a
secure local/CI secret store to sign a release. The debug build does not need
these values.

## Offline mode

Bookings and owner walk-in orders are persisted in Hive before being sent to
Supabase. Pending orders are retried when connectivity returns and at app
startup; the owner/customer views show the pending count and sync errors. The
customer wash list and owner financial report use the latest locally cached
snapshot when a network request fails.

The client assigns UUIDs to queued orders for retry-safe insertion. Verify that
the deployed `orders.id` column accepts client-supplied UUIDs before enabling
offline order sync. Offline support does not include PIN login, image uploads,
settings changes, status updates, complaints, offers, or expense entry; those
operations still require Supabase connectivity.

## Getting Started

A few resources to get you started if this is your first Flutter project:

- https://flutter.dev/docs/get-started/codelab
- https://flutter.dev/docs/cookbook

For help getting started with Flutter, view our
https://flutter.dev/docs, which offers tutorials,
samples, guidance on mobile development, and a full API reference.

## Getting Started: FlutLab - Flutter Online IDE

- How to use FlutLab? Please, view our https://flutlab.io/docs
- Join the discussion and conversation on https://flutlab.io/residents
