# Notification Demo Test Guide

This guide covers the Supabase-backed inbox, notification preferences, device
tokens, and FCM push dispatch.

## Delivery guarantees

- Supabase is the source of truth for inbox rows, preferences, and tokens.
- FCM is used only for delivery.
- Dispatch is **at-least-once**. FCM accepting a request does not prove that a
  device displayed the notification, and a retry after an unconfirmed send may
  duplicate a push. The dispatch ledger prevents concurrent duplicate work and
  records partial progress; it cannot provide exactly-once device display.

## Prerequisites

- Supabase project URL and service-role key.
- Firebase project with an Android app and a service-account JSON key.
- An operator with permission to apply the notification migrations.
- Backend dependencies installed from `Backend/requirements.txt`.
- Flutter app configured with `google-services.json`.
- A test user with at least one active row in `user_device_tokens`.

Do not commit real keys, `Backend/.env`, or `google-services.json`. Dispatch
will return HTTP 503 when `NOTIFICATION_DISPATCH_SECRET` is unset or blank and
HTTP 401 when the request header is missing or incorrect.

## Apply and verify the database migrations

The migration files' presence does not mean they are installed. No migration
is applied automatically by this guide. First have an authorized operator
check migration history in the intended Supabase project:

```sql
select version
from supabase_migrations.schema_migrations
where version in (
  '20261210153000',
  '20261210183500',
  '20261210210000'
)
order by version;
```

Apply only missing migrations, in timestamp order:

1. `supabase/migrations/20261210153000_create_notifications_table.sql`
2. `supabase/migrations/20261210183500_add_push_tokens_and_preferences.sql`
3. `supabase/migrations/20261210210000_add_notification_dispatch_ledger.sql`

If the earlier notification tables already exist and their migrations are
recorded as applied, do not run those migrations again; apply only the missing
dispatch-ledger migration. For manual application, open the target project's
SQL Editor and run the contents of each missing file separately after review.
Do not recreate or replace existing notification tables, and do not apply any
remote migration without explicit operator authorization. Do not run
`supabase db push` as part of this demo because it may apply other pending
migrations. SQL Editor execution does not update Supabase CLI migration
history; after successful manual execution, reconcile the version records using
the team's approved migration-history process before using automated deploys.

After applying, verify the expected objects and privileges in the same project:

```sql
select
  to_regclass('public.notifications') as notifications_table,
  to_regclass('public.user_device_tokens') as device_tokens_table,
  to_regclass('public.user_notification_preferences') as preferences_table,
  to_regclass('public.notification_dispatch_events') as dispatch_ledger;

select column_name
from information_schema.columns
where table_schema = 'public'
  and table_name = 'notifications'
  and column_name = 'event_key';

select
  has_function_privilege(
    'anon',
    'public.claim_notification_dispatch_event(uuid,text,text,integer,integer)'::regprocedure,
    'EXECUTE'
  ) as anon_can_claim,
  has_function_privilege(
    'authenticated',
    'public.claim_notification_dispatch_event(uuid,text,text,integer,integer)'::regprocedure,
    'EXECUTE'
  ) as authenticated_can_claim,
  has_function_privilege(
    'service_role',
    'public.claim_notification_dispatch_event(uuid,text,text,integer,integer)'::regprocedure,
    'EXECUTE'
  ) as service_role_can_claim,
  has_function_privilege(
    'anon',
    'public.finalize_notification_dispatch_event(uuid,uuid,text,boolean,text,integer,integer,integer,uuid[],uuid[],text,integer)'::regprocedure,
    'EXECUTE'
  ) as anon_can_finalize,
  has_function_privilege(
    'authenticated',
    'public.finalize_notification_dispatch_event(uuid,uuid,text,boolean,text,integer,integer,integer,uuid[],uuid[],text,integer)'::regprocedure,
    'EXECUTE'
  ) as authenticated_can_finalize,
  has_function_privilege(
    'service_role',
    'public.finalize_notification_dispatch_event(uuid,uuid,text,boolean,text,integer,integer,integer,uuid[],uuid[],text,integer)'::regprocedure,
    'EXECUTE'
  ) as service_role_can_finalize;

select
  p.proname,
  pg_get_userbyid(p.proowner) as function_owner,
  p.proconfig as function_settings
from pg_proc p
where p.oid in (
  'public.claim_notification_dispatch_event(uuid,text,text,integer,integer)'::regprocedure,
  'public.finalize_notification_dispatch_event(uuid,uuid,text,boolean,text,integer,integer,integer,uuid[],uuid[],text,integer)'::regprocedure
)
order by p.proname;

select
  c.relrowsecurity as rls_enabled,
  has_table_privilege('anon', c.oid, 'SELECT') as anon_can_select,
  has_table_privilege('anon', c.oid, 'INSERT') as anon_can_insert,
  has_table_privilege('anon', c.oid, 'UPDATE') as anon_can_update,
  has_table_privilege('anon', c.oid, 'DELETE') as anon_can_delete,
  has_table_privilege('authenticated', c.oid, 'SELECT') as authenticated_can_select,
  has_table_privilege('authenticated', c.oid, 'INSERT') as authenticated_can_insert,
  has_table_privilege('authenticated', c.oid, 'UPDATE') as authenticated_can_update,
  has_table_privilege('authenticated', c.oid, 'DELETE') as authenticated_can_delete,
  has_table_privilege('service_role', c.oid, 'SELECT') as service_role_can_select
from pg_class c
join pg_namespace n on n.oid = c.relnamespace
where n.nspname = 'public'
  and c.relname = 'notification_dispatch_events';
```

Expected: the ledger table exists; both anonymous/authenticated execute checks
are false; both service-role checks are true; both functions show
`search_path=pg_catalog, public`; and the owner is a trusted migration role
(normally `postgres` in Supabase). The final query should show RLS enabled,
all listed `anon`/`authenticated` table privileges false, and
`service_role_can_select` true. The migration history should include the
versions that were applied.

## Backend environment

Set these in `Backend/.env` (see `Backend/.env.example`):

```env
SUPABASE_URL=https://<project>.supabase.co
SUPABASE_SERVICE_ROLE_KEY=<service-role-key>
NOTIFICATION_DISPATCH_SECRET=<long-random-secret>
FCM_SERVICE_ACCOUNT_JSON=<absolute-path-to-service-account.json>
```

`SUPABASE_URL`, `SUPABASE_SERVICE_ROLE_KEY`, and
`NOTIFICATION_DISPATCH_SECRET` are required for dispatch. FCM service-account
credentials are required for real push delivery; without them, inbox writes
can still succeed but push is reported as `not_configured`. Keep the service
account JSON outside the repository. Generate a high-entropy secret in
PowerShell and copy it directly into the local `.env`; do not paste it into
chat, source control, or logs:

```powershell
$secretBytes = New-Object byte[] 32
$rng = [System.Security.Cryptography.RandomNumberGenerator]::Create()
$rng.GetBytes($secretBytes)
$dispatchSecret = [Convert]::ToBase64String($secretBytes)
$dispatchSecret
```

Optional timing overrides:

```env
NOTIFICATION_DISPATCH_LEASE_SECONDS=120
NOTIFICATION_DISPATCH_MAX_ATTEMPTS=5
NOTIFICATION_DISPATCH_RETRY_DELAY_SECONDS=60
```

Start the backend from `Backend/`:

```powershell
python -m uvicorn api.app:app --host 127.0.0.1 --port 8000
```

## Start the Flutter app

In another PowerShell window, from the repository root:

```powershell
Set-Location .\Frontend
flutter devices
flutter run -d <device-id>
```

Sign in as the test user and enable notifications in the profile settings.
For FCM, the target must have the matching Firebase Android configuration,
Google Play services, notification permission, and a registered device token.

## Manual dispatch request

```powershell
$eventKey = "demo:heat-alert:$([guid]::NewGuid().ToString())"
$headers = @{
  "Content-Type" = "application/json"
  "X-Notification-Dispatch-Secret" = "<same-secret>"
}
$body = @{
  user_id = "<test-user-uuid>"
  event_key = $eventKey
  type = "heat_alert"
  title = "Heat alert"
  message = "Temperature is high in your selected area."
  action_route = "/urban-heat"
  metadata = @{ grid_id = 1 }
} | ConvertTo-Json

Invoke-RestMethod -Method Post `
  -Uri "http://127.0.0.1:8000/notifications/dispatch" `
  -Headers $headers `
  -Body $body
```

## Demo scenarios

1. **Both preferences enabled**: inbox row is created, FCM is attempted, and
   the response reports `dispatch_status=sent` with
   `push_status=sent` when at least one token succeeds.
2. **In-app enabled, push disabled**: inbox row is created, FCM is skipped, and
   the response reports `push_status=skipped`. Change the test user's
   preferences in the app or Supabase table editor before making a new request.
3. **In-app disabled, push enabled**: no inbox row is created, FCM is attempted,
   and a repeated request with the same `event_key` is deduplicated by the
   dispatch ledger.
4. **Both disabled**: no inbox row and no push; the event is finalized as sent
   with `push_status=skipped`.
5. **Duplicate completed event**: repeat scenario 1 with the same
   `user_id + event_key`; the second response has `duplicate=true` and no new
   inbox row or FCM send. Reuse `$body`/`$eventKey` for this check; generate a
   new GUID for every distinct event.
6. **Concurrent duplicate event**: send the same request twice at the same time;
   exactly one request should claim the event and at most one FCM send occurs.
7. **Transient FCM failure**: simulate a 500/429 or network error for one token;
   the response should be `push_status=partial` or `failed`, and a later retry
   should target only tokens not already delivered.
8. **Invalid token**: simulate an FCM 404/`UNREGISTERED` response; the token
   should be marked inactive and the response should count it in
   `tokens_invalidated`.
9. **No active tokens**: remove/deactivate all tokens; the inbox row is still
   saved and the response reports `push_status=no_tokens`.
10. **Missing FCM credentials**: remove `FCM_SERVICE_ACCOUNT_JSON`; the inbox
    row is saved, push is not attempted, and the response reports
    `push_status=not_configured`, not a false successful push.
11. **Supabase write failure**: force an inbox insert error; the response must
    be `dispatch_status=failed`, push must not be attempted, and the ledger must
    be retryable.
12. **Logout cleanup**: sign out; the device token should be deactivated for the
    signed-out user and local notification caches cleared.
13. **Account switching**: sign in as user A, then user B on the same device;
    the token should be active for B and deactivated for A.
14. **Route safety**: deliver a notification with an external URL such as
    `https://example.com`; the app must ignore it. A route such as `/planning`
    should navigate internally.

## Automated checks

From `Backend/`:

```powershell
python -m pip install pytest
python -m pytest tests -q
```

From `Frontend/`:

```powershell
flutter test
flutter analyze
flutter build apk --debug
```

The backend tests mock Supabase RPCs and FCM; they do not send real pushes. A
real-device FCM check requires Firebase service-account credentials, matching
Android app configuration, and a physical device or a Google Play-enabled
emulator with notification permission. A browser or ordinary emulator without
Google Play services cannot verify device push delivery.

## Known limitation

If the dispatch ledger cannot be finalized after a send, the API reports
`ledger_updated=false` and warns that an automatic retry may resend the push.
This is expected under at-least-once delivery and should be treated as a
delivery-unknown outcome, not as exactly-once success. A crash or lost response
after FCM accepts a send but before its token ID is persisted has the same
duplicate-on-retry risk. FCM acceptance does not prove that the operating
system displayed the notification.
