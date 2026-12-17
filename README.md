# UrbanHeat AI

**Urban heat island monitoring and weekly land surface temperature (LST) forecasting for Kota Malang, East Java, Indonesia.**

UrbanHeat AI brings together a Flutter mobile application, a FastAPI backend, and two scikit-learn models behind a Supabase (PostgreSQL) data layer. The application maps land surface temperature across **116 grid points in five districts**, predicts weekly LST with **Model 1 (ExtraTrees)**, explains each prediction with **SHAP**, describes spatial anomalies with **Model 2 (HistGradientBoosting)**, ranks hotspots against the city mean, and turns model outputs into rule-based heat mitigation and planning options.

| At a glance | |
| --- | --- |
| Study area | Kota Malang — 116 grid points, 5 districts (Blimbing, Kedungkandang, Klojen, Lowokwaru, Sukun) |
| Time unit | Monday–Sunday week (`week_start`, ISO date of the Monday) |
| Model 1 | ExtraTreesRegressor — weekly absolute LST (°C) |
| Model 2 | HistGradientBoostingRegressor — weekly spatial anomaly (°C), a separate layer |
| Explainability | SHAP values for Model 1 (one contribution per input feature) |
| Backend | FastAPI (Python 3.12) reading Supabase over PostgREST |
| Frontend | Flutter (Android, iOS, macOS, Windows) |
| Status | Weekly Model 1 v1 + SHAP integrated (December 2026) |

---

## Overview

Urban heat is not uniform across a city. Surface materials, vegetation cover, built-up density, and location all shape how hot a neighbourhood becomes. UrbanHeat AI models this at the scale of **1 km-class grid points covering Kota Malang** and presents the results in a form that is useful for planning and public communication:

- **What is hot now?** A gridded LST heatmap for any week in the available archive.
- **What is likely next?** Weekly LST predictions from Model 1 for upcoming weeks (when the required input features are available).
- **Why this value?** SHAP decomposition of each Model 1 prediction into base value and feature contributions.
- **How does this point compare with the city?** Model 2 spatial anomaly and hotspot ranking.
- **What could be done about it?** Rule-based mitigation recommendations derived from the same inputs, plus planning and PDF reporting.

The system is designed to be **honest about its inputs and provenance**. Predictions are computed from archived features at request time and are not silently persisted; dataset version, quality flags, and calibration metadata travel with API responses; and model limitations are documented below.

---

## Key features

### Heatmap and grid exploration
- 116-point grid with weekly LST (`Model 1`) and spatial anomaly (`Model 2`) layers.
- Location-aware selection: the app finds the nearest grid point to the user's location.
- Week picker backed by `GET /weeks/available`, covering the union of the archived weekly sources (verified up to `2026-12-21`).
- Response metadata includes dataset version, data-quality flags, Model 1 calibration metadata, and source notes.
- Decluttered map presentation with a quality banner and environmental indicators.

### Weekly prediction with SHAP
- `POST /predict` returns a Model 1 LST prediction for a `(point_id, week_start)` pair.
- SHAP values are computed alongside the prediction: base value plus one contribution per feature, additive to the predicted value.
- Prediction results, contributing factors, and the PDF report all present the same explanation.
- Predictions are **not persisted** by the API (`prediction_persisted = false`); archived weekly predictions are produced by the import scripts in `Backend/scripts/`.

### Hotspots and district outlook
- `GET /hotspots` ranks grid points by predicted LST against the city mean for the selected week.
- `GET /weekly-lst` serves the district-level weekly archive (`weekly_lst_prediction`) for the five districts.
- Forecast and hindcast weeks are labelled so past evaluation weeks are not presented as future forecasts.

### Mitigation and planning
- `GET /mitigations` combines the Model 1 LST estimate, Model 2 spatial anomaly, NDVI/NDBI inputs, and data-quality signals into:
  - **data-driven recommendations** triggered by input thresholds (for example, low NDVI or elevated NDBI);
  - **contextual prevention** options that do not depend on a specific grid threshold;
  - **personal heat protection** guidance.
- Recommendations are rule-based planning options, not measured cooling impacts; each recommendation carries its `origin`, `reason`, `evidence`, and `planning_eligible` flag.
- Planning lets signed-in users save mitigation actions with source context (grid point, week, recommendation) under per-user row-level security.

### Accounts, notifications, and reporting
- Supabase Auth: email/password registration and login, password reset, and Google Sign-In on Android.
- Profile screen, onboarding, privacy policy, and project information pages.
- Push notifications via Firebase Cloud Messaging (FCM v1), dispatched from the backend with a private ledger and FCM device tokens; notification centre and per-user preferences in the app.
- In-app PDF report with prediction, SHAP table, mitigation recommendations, and quality metadata; Android download support.

---

## Architecture

```
┌─────────────────────────────┐   HTTPS / JSON   ┌──────────────────────────────┐   PostgREST   ┌───────────────────────┐
│  Flutter application        │ ───────────────▶ │  FastAPI backend             │ ─────────────▶ │  Supabase              │
│  Frontend/                  │ ◀─────────────── │  Backend/api                 │ ◀───────────── │  PostgreSQL + Auth     │
│  • Home / Heatmap           │                  │  • weeks / heatmap / predict │                │  Storage (avatars)     │
│  • Prediction / SHAP        │                  │  • hotspots / weekly-lst     │                └───────────────────────┘
│  • Mitigation / Planning    │                  │  • mitigations / dispatch    │
│  • PDF report               │                  │                              │
└──────────────┬──────────────┘                  └──────────────┬───────────────┘
               │ Supabase Auth + user tables                    │ joblib + SHAP
               │ (publishable key)                              ▼
               ▼                                    Backend/UrbanHeat_AI_Fixed_Package/
        Supabase (RLS-protected)                    • urbanheat_extratrees_lst_v1_fixed.joblib
                                                    • urbanheat_spatial_anomaly_hgb_v1_fixed.joblib
```

### Weekly data flow

1. **Archived inputs** live in Supabase. The primary source for `/heatmap` and `/predict` is the Model 1 archive (`urban_heat_ml_weekly_model1_v1_fixed`), which stores the weekly features and real LST for the `train`, `holdout`, and `forecast` splits. When the archive has no row for a point/week, the backend falls back to `weekly_lst_prediction_point`.
2. **Prediction is computed at request time.** The backend loads both joblib models once and evaluates the requested rows:
   - Model 1: absolute weekly LST in °C with the stored calibration offset;
   - Model 2: spatial anomaly in °C as a separate layer (the two layers are never averaged or added).
3. **SHAP** is computed for Model 1 predictions and returned as a base value plus feature contributions.
4. **District outlook** is served by `/weekly-lst` from `weekly_lst_prediction`.
5. **Offline jobs** regenerate weekly archives and predictions (`Backend/scripts/import_weekly_archive.py`, `import_weekly_lst_outputs.py`); the API itself only reads.

---

## Repository structure

```
UrbanHeat_AI/
├── Backend/                     FastAPI service, repository, model loader, tests, scripts
│   ├── api/
│   │   ├── app.py               Application entry point and router registration
│   │   ├── config.py            Settings (pydantic-settings, Backend/.env)
│   │   ├── models_loader.py     Loads inference package, joblib models, SHAP and feature frames
│   │   ├── mitigation_rules.py  Rule-based mitigation recommendations
│   │   ├── calibration.py       Calibration metadata
│   │   ├── quality.py           Data-quality metadata
│   │   ├── schemas.py           Request/response models
│   │   ├── repositories/        Supabase/PostgREST data access
│   │   └── routes/              health, weeks, heatmap, predict, points, observations,
│   │                            hotspots, weekly_lst, mitigations, notifications
│   ├── UrbanHeat_AI_Fixed_Package/UrbanHeat_AI_Fixed_Package/
│   │   ├── inference.py         Shared inference helpers
│   │   ├── models/              Model artifacts (joblib files are not stored in Git)
│   │   ├── datasets/            Weekly aligned dataset
│   │   └── evaluation/          Holdout metrics and comparison artifacts
│   ├── ml/                      Experimental training/evaluation utilities (not imported by the API)
│   ├── scripts/                 Weekly archive and archive-output importers
│   ├── tests/                   Backend API, calibration, quality, notifications, security tests
│   ├── docs/                    Deployment and migration guide
│   └── requirements.txt
├── Frontend/                    Flutter application
│   ├── lib/
│   │   ├── app/                 Router and app configuration
│   │   ├── core/                Config, notifications, shared services
│   │   ├── data/                Notification and planning repositories/models
│   │   ├── features/            auth, onboarding, profile, urban_heat
│   │   └── shared/              Widgets, services (nearest point, location, map)
│   └── test/                    Unit, widget, and contract tests
├── ML1/                         Exploration notebooks and datasets (early LST modelling)
├── ML2/                         Exploration datasets (grid, LST, precipitation, road density)
├── Document/                    PBL proposal, UTS, and QA audit documents (PDF)
├── docs/                        Integration audit, verification notes, SQL helpers
├── supabase/                    Migrations and Supabase CLI configuration
└── README.md
```

---

## Technology stack

| Layer | Technologies |
| --- | --- |
| Mobile/desktop app | Flutter, Dart (`sdk: ^3.13.0`), `go_router`, `flutter_map` + `latlong2`, `geolocator`, `google_fonts`, `image_picker`, `shared_preferences`, `pdf`, `http`/`dio` |
| Authentication and data client | `supabase_flutter`, `flutter_dotenv` (frontend holds only the publishable key) |
| Notifications | `firebase_core`, `firebase_messaging`, `flutter_local_notifications`, `timezone`; FCM v1 dispatch from the backend |
| Backend | FastAPI 0.165, Uvicorn 0.55, pydantic-settings, supabase-py 2.34, pandas, joblib, httpx, requests, google-auth |
| Models | scikit-learn 1.8.0 (ExtraTreesRegressor, HistGradientBoostingRegressor), SHAP 0.54.1 |
| Data platform | Supabase (PostgreSQL, Auth, Storage, row-level security), Supabase CLI migrations |
| ML experiments | Python, pandas/NumPy/scikit-learn, Jupyter notebooks in `ML1/` and `ML2/` |

---

## Data and models

### Grid and weekly data

- **Grid:** 116 points in `urban_heat_grid_points`, grouped into the five Kota Malang districts.
- **Week:** Monday–Sunday, identified by the Monday date (`week_start`); requests must use a Monday.
- **Observed LST:** satellite-derived weekly LST (`lst_weekly_real` in the Model 1 archive).
- **Input features:** NDVI and NDBI composites, `aqua_share` (share of Aqua observations), seasonal terms, and for Model 2 also weather, CHIRPS precipitation, and lunisolar calendar features.
- **Dataset versions:** `urban_heat_dataset_versions` controls which dataset version is in use. Production requires **exactly one** row with `status = 'active'` and `grid_count = 116`. If no active version exists, the API fails fast with HTTP `503` instead of guessing.

### Model 1 — weekly absolute LST (`urbanheat_extratrees_lst_v1_fixed`)

- **Algorithm:** ExtraTreesRegressor.
- **Target:** actual weekly LST (`lst_weekly_real`, °C).
- **Features (7):** `latitude`, `longitude`, `ndvi`, `ndbi`, `aqua_share`, `doy_sin`, `doy_cos`.
- **Inference:** `model.predict(X) - offset_c`, with `offset_c = 0.5631954905374161` stored in the joblib bundle. The offset was carried over from the previous package rather than tuned on the holdout.
- **Role:** the single primary source of absolute LST in the application; used by `/heatmap`, `/predict`, `/hotspots`, `/mitigations`, and the PDF report.

### Model 2 — spatial anomaly (`urbanheat_spatial_anomaly_hgb_v1_fixed`)

- **Algorithm:** HistGradientBoostingRegressor.
- **Target:** the grid point's weekly anomaly relative to the city mean for the same week (°C).
- **Features (22):** location and NDVI/NDBI terms (including interactions), weather variables (`T2M_MAX`, `ALLSKY_SFC_SW_DWN`, `RH2M`, radiation–humidity ratio), CHIRPS precipitation and 3-day/7-day lags, lunisolar/calendar terms, and imputation-share indicators.
- **Role:** a separate anomaly layer. Model 2 is **not** a second LST model, and its anomaly is not added to the Model 1 LST.

### Evaluation protocol and results

Both models were evaluated on the same chronological holdout, with no random row split:

- **Training:** `2025-03-03` to `2026-04-27`
- **Holdout:** `2026-05-04` to `2026-09-28` (22 full weeks, excluded from training)
- **Matched point-week rows:** 2,518
- **Model 2 quality rule:** at least 2 non-imputed LST observations per point-week, complete 7-day weeks only
- **Model 1 training rows:** 4,758

| Model | Holdout n | MAE (°C) | RMSE (°C) | R² |
| --- | --- | --- | --- | --- |
| Model 1 — ExtraTrees LST | 2,518 | 0.846 | 1.065 | 0.692 |
| Model 2 — HGB spatial anomaly | 2,518 | 0.650 | 0.842 | 0.607 |

- The hybrid idea (Model 1 city mean + centered Model 2 anomaly) scored MAE 0.915 °C on the same holdout — worse than Model 1 alone — so the layers stay separate.
- Model 2's zero-anomaly baseline has MAE 1.077 °C, so the anomaly model adds information over assuming no anomaly.
- An additional **out-of-time check** on 538 archived LST observations (5 weeks, October–November 2026) produced MAE 1.38 °C, RMSE 1.59 °C, bias −0.04 °C, and R² 0.51. After removing per-week city-level offsets, the same predictions scored MAE 0.54 °C and R² 0.90. The sample is small (five weeks, mostly clear-sky weeks), so this is a monitoring result rather than a performance guarantee.

Full metrics, features, and predictions are stored in `Backend/UrbanHeat_AI_Fixed_Package/UrbanHeat_AI_Fixed_Package/evaluation/`.

---

## API reference

Base URL (local): `http://127.0.0.1:8000` — interactive OpenAPI docs at `/docs`.

| Method | Endpoint | Parameters / body | Purpose |
| --- | --- | --- | --- |
| GET | `/health` | — | API status, Supabase connectivity, and model readiness |
| GET | `/weeks/available` | `model=both\|model1\|model2`, `point_id` (optional) | Available weeks; `/heatmap` and `/predict` share the weekly v1 sources |
| GET | `/heatmap` | `week` (Monday, required), `model=both\|model1\|model2` | 116-point LST and anomaly layers with source, quality, and calibration metadata |
| POST | `/predict` | `{ "point_id": int, "week_start": "YYYY-MM-DD" }` | Model 1 LST prediction with SHAP base value and feature contributions; not persisted |
| GET | `/points/{point_id}` | — | Grid point metadata |
| GET | `/observations` | `source=urban_heat_observations\|malang_climate_pilot`, `limit` (1–1000), `point_id`, `since` | Historical observations |
| GET | `/hotspots` | `week` (Monday, required), `model=both\|model1`, `limit` (1–50) | Grid points ranked by predicted LST against the city mean |
| GET | `/weekly-lst` | `week` (Monday, optional; latest stored week if omitted) | District-level weekly predictions from `weekly_lst_prediction` |
| GET | `/mitigations` | `point_id`, `week` (Monday) | Heat context, data-driven and contextual recommendations, quality and calibration metadata |
| POST | `/notifications/dispatch` | Header `X-Notification-Dispatch-Secret`; JSON payload | FCM push dispatch with claim/finalize ledger |

Notes:

- The API is **read-only for heat data**; the only write path is `/notifications/dispatch`.
- Errors caused by unavailable data or dataset versions are returned as `503` with a descriptive `detail`; invalid parameters are `4xx`.
- Source priority is identical for `/heatmap` and `/predict`: the Model 1 archive first, `weekly_lst_prediction_point` as fallback.

---

## Getting started

### Prerequisites

- Python 3.12
- Flutter SDK (Dart `^3.13.0`) with Android SDK and/or Xcode for your target platform
- A Supabase project with the schema in `supabase/migrations`
- The two model artifacts (not stored in Git; see [Model artifacts](#model-artifacts)):
  - `urbanheat_extratrees_lst_v1_fixed.joblib`
  - `urbanheat_spatial_anomaly_hgb_v1_fixed.joblib`
- Optional: a Firebase project for push notifications

### 1. Database

Apply the migrations in `supabase/migrations/` in filename order, using the Supabase CLI or the SQL Editor. Note that:

- `20261215170000_harden_supabase_data_access.sql` requires `public.malang_climate_pilot` to exist first. Once applied, the backend must read internal tables with the **service-role key**.
- The backend requires activity data to be available through **one active dataset version**:

```sql
select id, version_code, status, grid_count
from public.urban_heat_dataset_versions;
```

The active row must have `grid_count = 116`. If the version is `validated` rather than `active`, the API returns `503` by design instead of silently changing production data. For **local development only**, you may set `ALLOW_VALIDATED_DATASET_FALLBACK=true` (or pin `ACTIVE_DATASET_VERSION_ID`); do not enable the fallback in production. See [Backend/docs/DEPLOYMENT_AND_MIGRATIONS.md](Backend/docs/DEPLOYMENT_AND_MIGRATIONS.md) for details.

### 2. Backend

```bash
cd Backend
python3.12 -m venv .venv
source .venv/bin/activate
pip install -r requirements.txt
cp .env.example .env          # then fill in the values
python run_server.py          # http://127.0.0.1:8000
```

Check that the service is up:

```bash
curl http://127.0.0.1:8000/health
```

Model artifacts must be present in:

```
Backend/UrbanHeat_AI_Fixed_Package/UrbanHeat_AI_Fixed_Package/models/
```

The models were serialized with **scikit-learn 1.8.0** and require the same version in the backend environment (`joblib` is listed alongside it in `requirements.txt`). SHAP 0.54.1 is installed through `requirements.txt` and is required for `/predict`.

### 3. Frontend

```bash
cd Frontend
cp .env.example .env          # then fill in the values
flutter pub get
flutter run
```

`Frontend/.env` is bundled as an app asset, so it must exist before building or running. It must contain **only** the Supabase URL, the publishable key, and the backend URL:

| Variable | Description |
| --- | --- |
| `SUPABASE_URL` | Supabase project URL |
| `SUPABASE_PUBLISHABLE_KEY` | Supabase anon/publishable key (never the service-role key) |
| `URBANHEAT_API_BASE_URL` | FastAPI backend URL; defaults to `http://10.0.2.2:8000` on the Android emulator and `http://127.0.0.1:8000` elsewhere |

For a physical Android device connected over USB:

```bash
adb reverse tcp:8000 tcp:8000
# and set URBANHEAT_API_BASE_URL=http://127.0.0.1:8000 in Frontend/.env
```

Supabase Auth setup:

- Enable the Email provider for email/password auth. If email confirmation is enabled, new users are sent to login instead of Home until they confirm.
- For Google Sign-In on Android, add `id.ac.polinema.urbanheat://login-callback` to **Authentication → URL Configuration → Redirect URLs**.
- For push notifications, configure Firebase and the backend dispatch settings below.

### Model artifacts

The `.joblib` files are intentionally not committed to Git. Keep them in the deployment environment and in local checkouts that need to serve predictions:

```
Backend/UrbanHeat_AI_Fixed_Package/UrbanHeat_AI_Fixed_Package/models/
├── urbanheat_extratrees_lst_v1_fixed.joblib
└── urbanheat_spatial_anomaly_hgb_v1_fixed.joblib
```

---

## Configuration

### Backend (`Backend/.env`)

| Variable | Required | Description |
| --- | --- | --- |
| `SUPABASE_URL` | Yes | Supabase project URL |
| `SUPABASE_SERVICE_ROLE_KEY` | Yes (production) | Backend-only key for internal tables; never expose to the Flutter app |
| `SUPABASE_KEY` / `SUPABASE_PUBLISHABLE_KEY` | Fallback only | Used when the service-role key is not set |
| `ACTIVE_DATASET_VERSION_ID` | Optional | Pin a dataset version UUID instead of resolving `status = 'active'` |
| `ALLOW_VALIDATED_DATASET_FALLBACK` | Local dev only | Allow exactly one `validated` version when no `active` row exists (default `false`) |
| `AQUA_SHARE_FALLBACK` | Optional | Explicit `aqua_share` fallback (0–1) when no satellite observation exists; reported in response warnings |
| `CORS_ALLOW_ORIGINS` | Yes | Comma-separated allowed web origins (localhost origins are also allowed by regex) |
| `NOTIFICATION_DISPATCH_SECRET` | For dispatch | Shared secret checked against `X-Notification-Dispatch-Secret`; dispatch returns `503` when unset |
| `FCM_SERVICE_ACCOUNT_JSON` | For dispatch | Firebase service-account JSON path or raw JSON; project ID is read from it |
| `NOTIFICATION_DISPATCH_LEASE_SECONDS` / `_MAX_ATTEMPTS` / `_RETRY_DELAY_SECONDS` | Optional | Dispatch ledger timing (defaults 120 s / 5 / 60 s) |
| `API_HOST` / `API_PORT` / `API_RELOAD` | Optional | Local server binding and reload (`127.0.0.1`, `8000`, `0`) |

`Backend/.env` and `Backend/secrets/` are ignored by Git. Never commit real keys, tokens, or service-account JSON.

### Frontend (`Frontend/.env`)

See the frontend table above. `Frontend/.env` is read through `flutter_dotenv` and bundled into the app; treat the publishable key as public and never place the service-role key there.

---

## Testing

No CI workflow is configured in this repository; run the checks locally before opening a pull request.

### Backend

```bash
cd Backend
.venv/bin/python -m pip install pytest
.venv/bin/python -m pytest -q
```

The backend test suite runs against faked repository and HTTP doubles and does not need a live Supabase connection. At the time of the weekly v1 integration (December 2026) it reported **90 passed** across `Backend/tests/` and `Backend/ml/tests/`.

### Frontend

```bash
cd Frontend
flutter analyze
flutter test
```

At the same point the Flutter suite reported **110 passed** (including `Frontend/test/` unit, widget, and contract tests) with a clean `dart analyze`.

---

## Limitations and interpretation

Read these before using predictions in reports or decisions:

- **Holdout results are hindcasts.** Holdout weeks (`2026-05-04` to `2026-09-28`) are in the past. They show how the pipeline performs on archived data, not that future weeks can be predicted without up-to-date inputs.
- **Future Model 1 predictions require current features.** Model 1 needs the latest NDVI/NDBI composite, `aqua_share`, and the target date. The app marks composite dates and composite age; do not present a prediction as current when the composite is stale.
- **Future Model 2 anomalies require target-week weather inputs.** Model 2 uses weather and CHIRPS features for the target week. Supply forecasts or a stated scenario; do not silently use actual future values.
- **Model 2 is not a causal explanation.** Low NDVI, high NDBI, rainfall, or lunar features are model inputs, not proven causes of heat.
- **SHAP explains the model, not the city.** SHAP contributions describe how Model 1 used its inputs for that prediction; they are not measured cooling effects.
- **Mitigation recommendations are rule-based planning options.** They are not measured cooling simulations. Thresholds are defined in `Backend/api/mitigation_rules.py` (for example, NDVI ≤ 0.25 for low vegetation, NDBI ≥ 0.05 for built-up surfaces, LST ≥ 35 °C for heat-context categories). Ambient temperatures in Kota Malang often sit around 30 °C, so high-LST context rules may trigger rarely.
- **Surface calibration is not yet available.** Model 1 remains `uncalibrated` until an independent, non-MODIS ground-truth reference dataset (at least 30 samples per surface category) and documented temporal/spatial validation are provided. Calibration metadata is reported alongside API responses.
- **Small samples and data quality.** Only clear-sky weeks have real LST observations; the out-of-time check covers five weeks (538 rows). Data quality flags, imputation shares, and quality metadata should be read together with any prediction.
- **The offset was inherited.** `offset_c = 0.5631954905374161` was carried over from the previous model package; it was not tuned on the holdout. Do not retune model inputs or offsets to improve reported metrics without a documented evaluation.
- **The two model layers are separate.** Model 1 LST and Model 2 anomaly are displayed separately and are never averaged or added.
- **Satellite LST is not air temperature.** It is not a human heat index or a health-risk diagnosis.

---

## Documentation

| Document | Contents |
| --- | --- |
| [Backend/docs/DEPLOYMENT_AND_MIGRATIONS.md](Backend/docs/DEPLOYMENT_AND_MIGRATIONS.md) | Migration status, dataset-version activation, environment checklist |
| [Backend/UrbanHeat_AI_Fixed_Package/UrbanHeat_AI_Fixed_Package/README.md](Backend/UrbanHeat_AI_Fixed_Package/UrbanHeat_AI_Fixed_Package/README.md) | Model package decisions, evaluation, data alignment, limitations |
| [Backend/ml/README.md](Backend/ml/README.md) | Experimental training/evaluation utilities and dataset validation |
| [Frontend/README.md](Frontend/README.md) | Flutter setup and Supabase auth configuration |
| [docs/Audit_Integrasi_Weekly_LST_Prediction.md](docs/Audit_Integrasi_Weekly_LST_Prediction.md) | Read-only integration audit of weekly LST sources and endpoints |
| [docs/Catatan_Flow_Prediksi_untuk_Kookie.md](docs/Catatan_Flow_Prediksi_untuk_Kookie.md) | Prediction flow notes |
| [docs/Hasil_Verifikasi_20261217.md](docs/Hasil_Verifikasi_20261217.md) | Verification results, out-of-time evaluation, database checks |
| [docs/Permintaan_Konfirmasi_untuk_Kookie.md](docs/Permintaan_Konfirmasi_untuk_Kookie.md) | Open questions and confirmations for the data owner |
| `docs/cek_*.txt`, `docs/sql_*.txt`, `docs/cell2_update_mingguan.txt` | Verification transcripts and SQL helpers |
| `Document/` | PBL proposal, UTS, and QA audit documents (PDF) |

---

## Development workflow

- `main` is the stable branch; `develop` is the integration branch. Work on feature branches created from `develop` and open a pull request back to `develop`.
- Keep each pull request focused, include tests for behaviour changes, and describe any data or model assumptions.
- Do not commit `.env` files, `Backend/secrets/`, or model `.joblib` artifacts.
- Do not change production data, model inputs, offsets, or dataset versions without the data owner's approval; verify changes read-only first and keep a backup.
- Keep the weekly definition consistent: `week_start` is the Monday date (Monday–Sunday), and every request that takes a week must use a Monday.

---

*UrbanHeat AI — Project-Based Learning (PBL) project. This README describes the system as integrated in December 2026.*
