-- Extend planning records with optional mitigation/source context.
-- Safe to apply after 20261215160000_create_user_plannings.sql.
-- Not applied automatically by this code change.

alter table public.user_plannings
  add column if not exists source_type text,
  add column if not exists source_point_id bigint,
  add column if not exists source_week_start date,
  add column if not exists source_recommendation_id text,
  add column if not exists source_latitude double precision,
  add column if not exists source_longitude double precision,
  add column if not exists source_label text;

create index if not exists idx_user_plannings_source
  on public.user_plannings (user_id, source_type, source_point_id, source_week_start, source_recommendation_id);

comment on column public.user_plannings.source_type is 'Optional source domain, e.g. mitigation_rule.';
comment on column public.user_plannings.source_point_id is 'Optional grid point id associated with the plan source.';
comment on column public.user_plannings.source_week_start is 'Optional model week (Monday) associated with the plan source.';
comment on column public.user_plannings.source_recommendation_id is 'Optional stable recommendation/rule id from source context.';
