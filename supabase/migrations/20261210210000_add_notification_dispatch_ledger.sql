-- Dedicated notification dispatch ledger.
--
-- The inbox table (`public.notifications`) is user-facing: a row is written only
-- when the user has in-app notifications enabled. It therefore cannot be used as
-- an idempotency ledger when push is enabled but in-app is disabled.
--
-- This additive table records one dispatch attempt per (user, event_key) so an
-- event can be claimed atomically before any inbox write or FCM send. It does not
-- modify existing tables or existing migrations.
--
-- Delivery semantics are at-least-once. FCM accepts a send request but cannot
-- prove that a device displayed the notification; a retry may duplicate a push.

create table if not exists public.notification_dispatch_events (
    id uuid primary key default gen_random_uuid(),
    user_id uuid not null references auth.users(id) on delete cascade,
    event_key text not null,
    event_type text not null,
    status text not null default 'pending'
        check (status in ('pending', 'processing', 'sent', 'failed')),
    in_app_saved boolean not null default false,
    push_status text not null default 'pending'
        check (push_status in (
            'pending',
            'skipped',
            'no_tokens',
            'not_configured',
            'sent',
            'partial',
            'failed',
            'invalid_tokens'
        )),
    tokens_targeted integer not null default 0 check (tokens_targeted >= 0),
    tokens_delivered integer not null default 0 check (tokens_delivered >= 0),
    tokens_invalidated integer not null default 0 check (tokens_invalidated >= 0),
    delivered_token_ids uuid[] not null default '{}',
    invalidated_token_ids uuid[] not null default '{}',
    attempt_count integer not null default 0 check (attempt_count >= 0),
    lease_token uuid,
    lease_expires_at timestamptz,
    last_error text,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now(),
    constraint notification_dispatch_events_user_event_key_key
        unique (user_id, event_key)
);

create index if not exists idx_notification_dispatch_events_status_lease
    on public.notification_dispatch_events (status, lease_expires_at);

alter table public.notification_dispatch_events enable row level security;

-- This ledger is server-managed only. Do not expose it to anon/authenticated.
revoke all on table public.notification_dispatch_events from public, anon, authenticated;
grant all on table public.notification_dispatch_events to service_role;

-- Atomic claim:
--   * first request inserts a `processing` row and wins the claim;
--   * concurrent/duplicate requests return the existing state without sending;
--   * a `failed` or expired-lease row may be reclaimed for retry;
--   * `sent` rows, active leases, and exhausted retries stay unclaimable.
create or replace function public.claim_notification_dispatch_event(
    p_user_id uuid,
    p_event_key text,
    p_event_type text,
    p_lease_seconds integer default 120,
    p_max_attempts integer default 5
)
returns table (
    claimed boolean,
    event_id uuid,
    claim_token uuid,
    out_status text,
    in_app_saved boolean,
    push_status text,
    tokens_targeted integer,
    tokens_delivered integer,
    tokens_invalidated integer,
    delivered_token_ids uuid[],
    invalidated_token_ids uuid[],
    attempt_count integer,
    lease_expires_at timestamptz
)
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
    v_row public.notification_dispatch_events%rowtype;
    v_now timestamptz := now();
    v_token uuid := gen_random_uuid();
begin
    if p_user_id is null then
        raise exception 'user_id_required';
    end if;
    if p_event_key is null or btrim(p_event_key) = '' then
        raise exception 'event_key_required';
    end if;
    if p_event_type is null or btrim(p_event_type) = '' then
        raise exception 'event_type_required';
    end if;
    if p_lease_seconds is null or p_lease_seconds < 1 then
        raise exception 'lease_seconds_invalid';
    end if;
    if p_max_attempts is null or p_max_attempts < 1 then
        raise exception 'max_attempts_invalid';
    end if;

    insert into public.notification_dispatch_events as e (
        user_id,
        event_key,
        event_type,
        status,
        attempt_count,
        lease_token,
        lease_expires_at,
        updated_at
    )
    values (
        p_user_id,
        p_event_key,
        p_event_type,
        'processing',
        1,
        v_token,
        v_now + make_interval(secs => p_lease_seconds),
        v_now
    )
    on conflict on constraint notification_dispatch_events_user_event_key_key do nothing
    returning * into v_row;

    if v_row.id is not null then
        return query select
            true,
            v_row.id,
            v_row.lease_token,
            v_row.status,
            v_row.in_app_saved,
            v_row.push_status,
            v_row.tokens_targeted,
            v_row.tokens_delivered,
            v_row.tokens_invalidated,
            v_row.delivered_token_ids,
            v_row.invalidated_token_ids,
            v_row.attempt_count,
            v_row.lease_expires_at;
        return;
    end if;

    -- Serialize all decisions about an existing event for this user/key.
    select *
      into v_row
      from public.notification_dispatch_events
     where user_id = p_user_id
       and event_key = p_event_key
       for update;

    if v_row.id is null then
        return query select
            false,
            null::uuid,
            null::uuid,
            'failed'::text,
            false,
            'failed'::text,
            0,
            0,
            0,
            '{}'::uuid[],
            '{}'::uuid[],
            0,
            null::timestamptz;
        return;
    end if;

    if v_row.status = 'sent' then
        return query select
            false,
            v_row.id,
            null::uuid,
            v_row.status,
            v_row.in_app_saved,
            v_row.push_status,
            v_row.tokens_targeted,
            v_row.tokens_delivered,
            v_row.tokens_invalidated,
            v_row.delivered_token_ids,
            v_row.invalidated_token_ids,
            v_row.attempt_count,
            v_row.lease_expires_at;
        return;
    end if;

    if v_row.status = 'processing'
       and v_row.lease_expires_at is not null
       and v_row.lease_expires_at > v_now then
        return query select
            false,
            v_row.id,
            null::uuid,
            v_row.status,
            v_row.in_app_saved,
            v_row.push_status,
            v_row.tokens_targeted,
            v_row.tokens_delivered,
            v_row.tokens_invalidated,
            v_row.delivered_token_ids,
            v_row.invalidated_token_ids,
            v_row.attempt_count,
            v_row.lease_expires_at;
        return;
    end if;

    if v_row.attempt_count >= p_max_attempts then
        if v_row.status = 'processing' then
            update public.notification_dispatch_events
               set status = 'failed',
                   lease_token = null,
                   lease_expires_at = null,
                   last_error = coalesce(last_error, 'attempt_limit_reached'),
                   updated_at = v_now
             where id = v_row.id
             returning * into v_row;
        end if;

        return query select
            false,
            v_row.id,
            null::uuid,
            v_row.status,
            v_row.in_app_saved,
            v_row.push_status,
            v_row.tokens_targeted,
            v_row.tokens_delivered,
            v_row.tokens_invalidated,
            v_row.delivered_token_ids,
            v_row.invalidated_token_ids,
            v_row.attempt_count,
            v_row.lease_expires_at;
        return;
    end if;

    if v_row.status = 'failed'
       and v_row.lease_expires_at is not null
       and v_row.lease_expires_at > v_now then
        return query select
            false,
            v_row.id,
            null::uuid,
            v_row.status,
            v_row.in_app_saved,
            v_row.push_status,
            v_row.tokens_targeted,
            v_row.tokens_delivered,
            v_row.tokens_invalidated,
            v_row.delivered_token_ids,
            v_row.invalidated_token_ids,
            v_row.attempt_count,
            v_row.lease_expires_at;
        return;
    end if;

    update public.notification_dispatch_events
       set status = 'processing',
           attempt_count = v_row.attempt_count + 1,
           lease_token = v_token,
           lease_expires_at = v_now + make_interval(secs => p_lease_seconds),
           last_error = null,
           updated_at = v_now
     where id = v_row.id
     returning * into v_row;

    return query select
        true,
        v_row.id,
        v_row.lease_token,
        v_row.status,
        v_row.in_app_saved,
        v_row.push_status,
        v_row.tokens_targeted,
        v_row.tokens_delivered,
        v_row.tokens_invalidated,
        v_row.delivered_token_ids,
        v_row.invalidated_token_ids,
        v_row.attempt_count,
        v_row.lease_expires_at;
end;
$$;

revoke all on function public.claim_notification_dispatch_event(
    uuid, text, text, integer, integer
) from public, anon, authenticated;
grant execute on function public.claim_notification_dispatch_event(
    uuid, text, text, integer, integer
) to service_role;

-- Finalize only the current claim. A stale worker whose lease has been
-- reclaimed cannot overwrite a newer attempt. Delivered/invalidated token IDs
-- are merged so a retry cannot forget earlier partial progress.
create or replace function public.finalize_notification_dispatch_event(
    p_event_id uuid,
    p_claim_token uuid,
    p_status text,
    p_in_app_saved boolean,
    p_push_status text,
    p_tokens_targeted integer,
    p_tokens_delivered integer,
    p_tokens_invalidated integer,
    p_delivered_token_ids uuid[],
    p_invalidated_token_ids uuid[],
    p_last_error text,
    p_retry_delay_seconds integer default 60
)
returns table (updated boolean)
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
    v_updated integer := 0;
begin
    if p_status is null or p_status not in ('sent', 'failed') then
        raise exception 'invalid_dispatch_status';
    end if;
    if p_push_status is null then
        raise exception 'push_status_required';
    end if;

    update public.notification_dispatch_events
       set status = p_status,
           in_app_saved = in_app_saved or coalesce(p_in_app_saved, false),
           push_status = p_push_status,
           tokens_targeted = greatest(coalesce(p_tokens_targeted, 0), 0),
           tokens_delivered = greatest(coalesce(p_tokens_delivered, 0), 0),
           tokens_invalidated = greatest(coalesce(p_tokens_invalidated, 0), 0),
           delivered_token_ids = (
               select coalesce(array_agg(distinct token_id), '{}'::uuid[])
                 from unnest(
                     delivered_token_ids || coalesce(p_delivered_token_ids, '{}'::uuid[])
                 ) as delivered(token_id)
           ),
           invalidated_token_ids = (
               select coalesce(array_agg(distinct token_id), '{}'::uuid[])
                 from unnest(
                     invalidated_token_ids || coalesce(p_invalidated_token_ids, '{}'::uuid[])
                 ) as invalidated(token_id)
           ),
           last_error = p_last_error,
           lease_token = null,
           lease_expires_at = case
               when p_status = 'failed'
                   then now() + make_interval(
                       secs => greatest(coalesce(p_retry_delay_seconds, 60), 0)
                   )
               else null
           end,
           updated_at = now()
     where id = p_event_id
       and lease_token = p_claim_token
       and status = 'processing';

    get diagnostics v_updated = row_count;
    return query select v_updated > 0;
end;
$$;

revoke all on function public.finalize_notification_dispatch_event(
    uuid, uuid, text, boolean, text, integer, integer, integer, uuid[], uuid[], text, integer
) from public, anon, authenticated;
grant execute on function public.finalize_notification_dispatch_event(
    uuid, uuid, text, boolean, text, integer, integer, integer, uuid[], uuid[], text, integer
) to service_role;
