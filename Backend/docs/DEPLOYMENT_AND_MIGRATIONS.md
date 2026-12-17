# UrbanHeat AI — Deployment, Migrations & Local Configuration Guide

## 1. Supabase Migrations Status & Order

### Applied Migrations (Already Applied to Target Supabase Project)

1. `supabase/migrations/20261215160000_create_user_plannings.sql` — **Applied**
   - Creates `public.user_plannings` with per-user RLS (`auth.uid() = user_id`) for `select`, `insert`, `update`, `delete` by `authenticated` users.
   - Grants `all` to `service_role`.
   - Required for remote synchronization of the Flutter Planning feature.

2. `supabase/migrations/20261216120000_extend_user_plannings_with_source_context.sql` — **Applied**
   - **Prerequisite:** Must be applied after `20261215160000_create_user_plannings.sql`.
   - Adds optional nullable `source_*` columns (`source_type`, `source_point_id`, `source_week_start`, `source_recommendation_id`, `source_latitude`, `source_longitude`, `source_label`) and `idx_user_plannings_source` for mitigation-to-planning provenance and duplicate detection.
   - Backward-compatible with existing `user_plannings` rows and RLS policies.

### Pending Migrations (Do Not Run Automatically on Production Without Review)

3. `supabase/migrations/20261215170000_harden_supabase_data_access.sql` — **Pending**
   - **Prerequisite:** `public.malang_climate_pilot` must already exist in the target database before applying this migration.
   - Enables RLS on `public.malang_climate_pilot` (`select` for `authenticated` users).
   - Enables RLS and revokes `public`/`anon`/`authenticated` access on internal grid, observation, dataset-version, and model tables (`urban_heat_grid_points`, `urban_heat_observations`, `urban_heat_ml_weekly_model1_v1_fixed`, `urban_heat_ml_weekly_model2_v1_fixed`, `urban_heat_data`, `urban_heat_dataset_versions`, `urban_heat_training_staging_v3`), granting access to `service_role`.
   - **Backend requirement:** Once applied, the FastAPI backend **must** use `SUPABASE_SERVICE_ROLE_KEY` (not `SUPABASE_PUBLISHABLE_KEY` or anon key) to read these internal tables.

## 2. Dataset Version Activation

- In `public.urban_heat_dataset_versions`, production requires **exactly one** row with `status = 'active'` and `grid_count = 116` (matching `public.urban_heat_grid_points`).
- If the production dataset is still `status = 'validated'`, the Backend API intentionally fails fast with an informative `503` diagnostic rather than silently mutating production data.
- For **local development only**, you may set `ALLOW_VALIDATED_DATASET_FALLBACK=true` (or pin `ACTIVE_DATASET_VERSION_ID=<uuid>`) in `Backend/.env`. Do **not** enable `ALLOW_VALIDATED_DATASET_FALLBACK` in production.

## 3. Environment Configuration Checklist (No Secrets Stored Here)

### Backend (`Backend/.env`)
- `SUPABASE_URL` — Supabase project URL.
- `SUPABASE_SERVICE_ROLE_KEY` — Backend-only service-role key (never place in `Frontend/.env`).
- `ACTIVE_DATASET_VERSION_ID` *(optional)* — Explicit dataset version UUID.
- `ALLOW_VALIDATED_DATASET_FALLBACK` *(local dev only, default `false`)* — Allows using a single `validated` dataset version locally.
- `CORS_ALLOW_ORIGINS` — Allowed web origins.
- `NOTIFICATION_DISPATCH_SECRET` — Shared secret for `POST /notifications/dispatch`.
- `FCM_SERVICE_ACCOUNT_JSON` — Firebase service account JSON path or string for FCM v1 dispatch.

### Frontend (`Frontend/.env`)
- `SUPABASE_URL` — Supabase project URL.
- `SUPABASE_PUBLISHABLE_KEY` — Supabase anon/publishable key.
- `URBANHEAT_API_BASE_URL` — FastAPI backend URL (defaults to `http://10.0.2.2:8000` on Android emulator, `http://127.0.0.1:8000` on desktop/web).

### External / Console Checklist
- **Supabase Auth → URL Configuration → Redirect URLs:** Include `id.ac.polinema.urbanheat://login-callback` for Android Google Sign-In.
- **Firebase:** Ensure `Frontend/android/app/google-services.json` matches the Firebase project used by `FCM_SERVICE_ACCOUNT_JSON`.
- **Surface Calibration:** Model 1 remains `uncalibrated` until an independent (non-MODIS) ground-truth reference dataset with >= 30 samples per surface category and documented temporal/spatial validation is provided.
