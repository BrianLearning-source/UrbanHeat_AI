-- User-owned planning records for the Flutter Planning feature.

create table if not exists public.user_plannings (
    id uuid primary key default gen_random_uuid(),
    user_id uuid not null references auth.users(id) on delete cascade,
    title text not null check (btrim(title) <> ''),
    description text not null default '',
    scheduled_at timestamptz not null,
    status text not null default 'upcoming'
        check (status in ('upcoming', 'completed')),
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
);

create index if not exists idx_user_plannings_user_scheduled_at
    on public.user_plannings (user_id, scheduled_at);

alter table public.user_plannings enable row level security;

revoke all on table public.user_plannings from public, anon, authenticated;
grant select, insert, update, delete on table public.user_plannings
    to authenticated;
grant all on table public.user_plannings to service_role;

drop policy if exists "Users can view own planning records"
    on public.user_plannings;
create policy "Users can view own planning records"
    on public.user_plannings
    for select
    to authenticated
    using (auth.uid() = user_id);

drop policy if exists "Users can insert own planning records"
    on public.user_plannings;
create policy "Users can insert own planning records"
    on public.user_plannings
    for insert
    to authenticated
    with check (auth.uid() = user_id);

drop policy if exists "Users can update own planning records"
    on public.user_plannings;
create policy "Users can update own planning records"
    on public.user_plannings
    for update
    to authenticated
    using (auth.uid() = user_id)
    with check (auth.uid() = user_id);

drop policy if exists "Users can delete own planning records"
    on public.user_plannings;
create policy "Users can delete own planning records"
    on public.user_plannings
    for delete
    to authenticated
    using (auth.uid() = user_id);
