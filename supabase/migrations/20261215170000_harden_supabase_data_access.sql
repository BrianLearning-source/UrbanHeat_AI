-- Reassert the intended Supabase access boundary.
--
-- Flutter reads malang_climate_pilot only after authentication.
-- FastAPI reads internal grid, observation and model tables with the
-- service-role key. Anonymous/client access to those internal tables is not
-- part of the application architecture.

alter table public.malang_climate_pilot enable row level security;

revoke all on table public.malang_climate_pilot
    from public, anon, authenticated;
grant select on table public.malang_climate_pilot to authenticated;
grant all on table public.malang_climate_pilot to service_role;

drop policy if exists "Authenticated users can read climate pilot data"
    on public.malang_climate_pilot;
create policy "Authenticated users can read climate pilot data"
    on public.malang_climate_pilot
    for select
    to authenticated
    using (true);

-- Internal tables may not exist in a fresh migration-only database because
-- the model tables are provisioned by the live project. Apply the boundary
-- only when each table exists.
do $$
declare
    table_name text;
begin
    foreach table_name in array array[
        'urban_heat_grid_points',
        'urban_heat_observations',
        'urban_heat_ml_weekly_model1_v1_fixed',
        'urban_heat_ml_weekly_model2_v1_fixed',
        'urban_heat_data',
        'urban_heat_dataset_versions',
        'urban_heat_training_staging_v3'
    ]
    loop
        if to_regclass(format('public.%I', table_name)) is not null then
            execute format(
                'alter table public.%I enable row level security',
                table_name
            );
            execute format(
                'revoke all on table public.%I from public, anon, authenticated',
                table_name
            );
            execute format(
                'grant all on table public.%I to service_role',
                table_name
            );
        end if;
    end loop;
end;
$$;
