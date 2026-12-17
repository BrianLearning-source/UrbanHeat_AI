-- Prepare user-scoped notifications table for UrbanHeat AI.
-- Note: Do not apply automatically without review.

create table if not exists public.notifications (
    id uuid primary key default gen_random_uuid(),
    user_id uuid not null references auth.users(id) on delete cascade,
    title text not null,
    message text not null,
    type text not null default 'general',
    is_read boolean not null default false,
    target_route text,
    created_at timestamptz not null default now()
);

create index if not exists idx_notifications_user_created_at
    on public.notifications (user_id, created_at desc);

create index if not exists idx_notifications_user_unread
    on public.notifications (user_id, is_read)
    where is_read = false;

alter table public.notifications enable row level security;

revoke all on table public.notifications from public, anon, authenticated;
grant select, update (is_read) on table public.notifications to authenticated;
grant all on table public.notifications to service_role;

drop policy if exists "Users can view own notifications" on public.notifications;
create policy "Users can view own notifications"
    on public.notifications
    for select
    to authenticated
    using (auth.uid() = user_id);

drop policy if exists "Users can mark own notifications read" on public.notifications;
create policy "Users can mark own notifications read"
    on public.notifications
    for update
    to authenticated
    using (auth.uid() = user_id)
    with check (auth.uid() = user_id);
