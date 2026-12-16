from pathlib import Path


ROOT = Path(__file__).resolve().parents[2]
MIGRATIONS = ROOT / "supabase" / "migrations"
PLANNING_MIGRATION = MIGRATIONS / "20261215160000_create_user_plannings.sql"
SECURITY_MIGRATION = MIGRATIONS / "20261215170000_harden_supabase_data_access.sql"


def _sql(path: Path) -> str:
    return " ".join(path.read_text(encoding="utf-8").lower().split())


def test_planning_migration_has_database_generated_uuid_and_auth_fk():
    sql = _sql(PLANNING_MIGRATION)

    assert "id uuid primary key default gen_random_uuid()" in sql
    assert "user_id uuid not null references auth.users(id) on delete cascade" in sql
    assert "status text not null default 'upcoming'" in sql
    assert "status in ('upcoming', 'completed')" in sql
    assert "scheduled_at timestamptz not null" in sql
    assert "created_at timestamptz not null default now()" in sql
    assert "updated_at timestamptz not null default now()" in sql


def test_planning_migration_enforces_authenticated_own_row_access():
    sql = _sql(PLANNING_MIGRATION)

    assert "alter table public.user_plannings enable row level security" in sql
    assert (
        "revoke all on table public.user_plannings "
        "from public, anon, authenticated"
    ) in sql
    assert "grant select, insert, update, delete" in sql
    assert "to authenticated" in sql
    assert "grant all on table public.user_plannings to service_role" in sql
    assert "for select" in sql
    assert "for insert" in sql
    assert "for update" in sql
    assert "for delete" in sql
    assert sql.count("auth.uid() = user_id") == 5
    assert "to anon" not in sql


def test_security_migration_keeps_climate_read_authenticated():
    sql = _sql(SECURITY_MIGRATION)

    assert "alter table public.malang_climate_pilot enable row level security" in sql
    assert (
        "revoke all on table public.malang_climate_pilot "
        "from public, anon, authenticated"
    ) in sql
    assert (
        "grant select on table public.malang_climate_pilot to authenticated"
    ) in sql
    assert "grant all on table public.malang_climate_pilot to service_role" in sql
    assert "to authenticated" in sql
    assert "using (true)" in sql


def test_security_migration_revokes_internal_anonymous_access():
    sql = _sql(SECURITY_MIGRATION)

    internal_tables = (
        "urban_heat_grid_points",
        "urban_heat_observations",
        "urban_heat_ml_weekly_model1_v1_fixed",
        "urban_heat_ml_weekly_model2_v1_fixed",
    )
    for table in internal_tables:
        assert table in sql

    assert (
        "revoke all on table public.%i from public, anon, authenticated"
    ) in sql
    assert "grant all on table public.%i to service_role" in sql
    assert "to anon" not in sql


def test_existing_user_owned_migrations_keep_ownership_policies():
    notifications = _sql(
        MIGRATIONS / "20261210153000_create_notifications_table.sql"
    )
    tokens = _sql(
        MIGRATIONS / "20261210183500_add_push_tokens_and_preferences.sql"
    )
    dispatch = _sql(
        MIGRATIONS / "20261210210000_add_notification_dispatch_ledger.sql"
    )
    planning = _sql(PLANNING_MIGRATION)

    assert "auth.uid() = user_id" in notifications
    assert "auth.uid() = user_id" in tokens
    assert "auth.uid() = user_id" in planning
    assert "revoke all on table public.notification_dispatch_events" in dispatch
    assert "to service_role" in dispatch
    assert "grant all on table public.notification_dispatch_events to anon" not in dispatch
    assert "grant execute on function public.claim_notification_dispatch_event" in dispatch


def test_security_migration_follows_planning_migration():
    assert SECURITY_MIGRATION.name > PLANNING_MIGRATION.name
