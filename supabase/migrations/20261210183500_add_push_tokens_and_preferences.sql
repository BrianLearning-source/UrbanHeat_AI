-- Prepare push device tokens, notification preferences, and event deduplication.
-- Note: Do not apply automatically without review.

alter table if exists public.notifications
    add column if not exists event_key text;

create unique index if not exists idx_notifications_user_event_key
    on public.notifications (user_id, event_key)
    where event_key is not null;

create table if not exists public.user_device_tokens (
    id uuid primary key default gen_random_uuid(),
    user_id uuid not null references auth.users(id) on delete cascade,
    token text not null,
    platform text not null default 'android',
    is_active boolean not null default true,
    updated_at timestamptz not null default now(),
    unique (user_id, token)
);

create index if not exists idx_user_device_tokens_user_active
    on public.user_device_tokens (user_id, is_active);

alter table public.user_device_tokens enable row level security;

revoke all on table public.user_device_tokens from public, anon, authenticated;
grant select, insert, update, delete on table public.user_device_tokens to authenticated;
grant all on table public.user_device_tokens to service_role;

drop policy if exists "Users can manage own device tokens" on public.user_device_tokens;
create policy "Users can manage own device tokens"
    on public.user_device_tokens
    for all
    to authenticated
    using (auth.uid() = user_id)
    with check (auth.uid() = user_id);

create table if not exists public.user_notification_preferences (
    user_id uuid primary key references auth.users(id) on delete cascade,
    in_app_enabled boolean not null default true,
    push_enabled boolean not null default true,
    updated_at timestamptz not null default now()
);

alter table public.user_notification_preferences enable row level security;

revoke all on table public.user_notification_preferences from public, anon, authenticated;
grant select, insert, update on table public.user_notification_preferences to authenticated;
grant all on table public.user_notification_preferences to service_role;

drop policy if exists "Users can manage own notification preferences" on public.user_notification_preferences;
create policy "Users can manage own notification preferences"
    on public.user_notification_preferences
    for all
    to authenticated
    using (auth.uid() = user_id)
    with check (auth.uid() = user_id);
