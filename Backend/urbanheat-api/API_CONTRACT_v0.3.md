# UrbanHeat AI — API Contract v0.3

**Status:** Current backend implementation + target weekly ML prediction contract
**Development base URL:** `http://127.0.0.1:8000`
**API prefix:** `/v1` (except `GET /health`)

> This document distinguishes endpoints that are implemented and tested from the target weekly ML prediction contract, which is not implemented yet. Do not treat the target contract as a live endpoint behavior until the ML integration and corresponding API changes have been completed.

---

## 1. Core data and prediction decisions

### 1.1 Daily observations and weekly prediction are different concepts

UrbanHeat AI uses two related but distinct data granularities:

| Data | Granularity | Purpose | Current location/status |
|---|---|---|---|
| Historical observation dataset v3 | Daily, per `point_id` and observation date | Historical observations, dashboard summaries, hotspots, and area details | Imported and validated in Supabase as `urban_heat_observations` |
| Weekly ML training dataset v2 | Weekly, per grid point and week | Training/evaluation data for the weekly LST model | Produced by the ML preprocessing pipeline; separate from the daily observation table |
| Weekly model prediction | Weekly, per grid point and prediction week | Forecast/prediction output for the selected week | Model artifact and inference notebook supplied; backend integration pending |

**Important:** the product's LST prediction cadence is **weekly, not daily**. The daily `date` field in the currently running dummy prediction endpoint is a legacy/temporary request shape. It must not be interpreted as a daily ML prediction contract.

The weekly preprocessing notebook uses a week-based input and produces predictions for weekly periods. The target API contract below uses `week_start` to express that period explicitly. Confirm the precise week-boundary convention with the ML preprocessing implementation before freezing the production contract; the supplied notebook uses Monday-start weeks for its demonstrated predictions.

### 1.2 Daily dataset currently stored in Supabase

| Property | Value |
|---|---:|
| Version code | `training_v3_multiyear_2021_2026` |
| Source file | `UrbanHeat_AI_dataset_training_multiyear_v3(2).csv` |
| Rows | 241,048 |
| Grid points | 116 |
| Period | 2021-01-31 to 2026-10-09 |
| Current status | `validated` |

The daily dataset is not to be overwritten by or mixed directly with the weekly ML CSV. Do not import the weekly CSV into `urban_heat_observations`, whose grain is one observation per grid point per date.

### 1.3 Weekly ML dataset supplied by the ML teammate

| Property | Value |
|---|---:|
| File | `UrbanHeat_AI_dataset_weekly_final.csv` |
| Rows | 7,426 |
| Grid points | 116 |
| Period | 2025-03-03 to 2026-10-05 |
| Model | ExtraTreesRegressor v2 |
| Target | Weekly LST (`lst_weekly_train` for training; `lst_weekly_real` for evaluation) |
| Model features | `latitude`, `longitude`, `ndvi`, `ndbi`, `aqua_share`, `doy_sin`, `doy_cos` |
| Model artifact | `urbanheat_weekly_model_v2.joblib` |
| Status | Model/inference supplied; backend integration pending |

The weekly model uses a 7-feature input and an offset correction recorded in the model metadata/notebook. The model is not yet integrated into FastAPI. SHAP/TreeExplainer has not yet been implemented, according to the ML teammate's confirmation.

---

## 2. Common conventions

- JSON request and response bodies use `Content-Type: application/json`.
- Dates use ISO format `YYYY-MM-DD`.
- Temperature fields ending in `_celsius` or explicitly documented as LST are in degrees Celsius.
- Geographic coordinates use decimal degrees (WGS 84).
- Validation errors use the common error envelope described in Section 9.
- `is_dummy: true` indicates dummy output. `is_dummy: false` indicates that the endpoint's result is based on the stated non-dummy source; it does not imply that every endpoint uses the ML model.

---

## 3. Health Check

**Status:** Implemented and tested
**Method:** `GET`
**Path:** `/health`

Checks that the FastAPI service can respond and reports the configured prediction provider. It does not currently verify Supabase connectivity or full ML readiness.

### Example response — `200 OK`

```json
{
  "status": "ok",
  "model_version": "dummy-0.2",
  "is_dummy": true
}
```

| Field | Type | Description |
|---|---|---|
| `status` | string | Service response status. |
| `model_version` | string | Version identifier reported by the currently configured predictor. |
| `is_dummy` | boolean | `true` while the dummy predictor is configured. |

---

## 4. Prediction Endpoint

**Status:** Current endpoint is implemented with a dummy predictor. Weekly ML contract is proposed and pending implementation.
**Method:** `POST`
**Current path:** `/v1/predict`

### 4.1 Current implementation (temporary dummy contract)

The current backend accepts a single `date` value because it still uses `DummyPredictor`. This is a temporary compatibility shape and is **not** evidence that the final ML model predicts daily LST.

#### Request

```json
{
  "latitude": -7.9797,
  "longitude": 112.6304,
  "date": "2026-10-09"
}
```

| Field | Type | Required | Description |
|---|---|---|---|
| `latitude` | number | Yes | Latitude of the requested location. |
| `longitude` | number | Yes | Longitude of the requested location. |
| `date` | string/date | Yes | Temporary date input for the dummy predictor. |

The coordinates are validated against the study-area bounding box configured in `app/config.py`.

#### Current response fields

```json
{
  "location": {
    "latitude": -7.9797,
    "longitude": 112.6304
  },
  "date": "2026-10-09",
  "predicted_lst_celsius": 34.78,
  "base_value_celsius": 30.5,
  "risk_level": "ELEVATED",
  "factors": [],
  "dimensions": [],
  "mitigations": [],
  "model_version": "dummy-0.2",
  "is_dummy": true,
  "generated_at": "2026-11-28T11:09:37Z"
}
```

The arrays above are abbreviated for documentation. Actual dummy responses include factor, dimension, and mitigation objects as defined by the Pydantic response schemas.

**Current implementation notes:**

- `model_version` is `dummy-0.2`.
- `is_dummy` is `true`.
- Factors and their contributions are generated by dummy logic; they are not actual SHAP values.
- Mitigations are generated by the current rule-based explanation service; they are not verified ML explanations.
- A request outside the study area returns `422 OUT_OF_STUDY_AREA`.

### 4.2 Target weekly ML prediction contract (not implemented yet)

The production prediction endpoint must express a **week**, not a single observation day. Recommended request shape:

```json
{
  "latitude": -7.9797,
  "longitude": 112.6304,
  "week_start": "2026-10-12"
}
```

| Field | Type | Required | Description |
|---|---|---|---|
| `latitude` | number | Yes | Latitude of the grid point/location. |
| `longitude` | number | Yes | Longitude of the grid point/location. |
| `week_start` | string/date | Yes | Start date identifying the weekly prediction period. The supplied notebook's demonstrated weeks start on Monday. |

The target response should explicitly identify the prediction period. A recommended shape is:

```json
{
  "location": {
    "latitude": -7.9797,
    "longitude": 112.6304
  },
  "prediction_period": {
    "week_start": "2026-10-12"
  },
  "predicted_lst_celsius": 31.25,
  "risk_level": "MODERATE",
  "model_version": "weekly-extratrees-v2",
  "is_dummy": false,
  "explanation_available": false,
  "generated_at": "2026-11-28T11:09:37Z"
}
```

Example numeric values above are placeholders, not actual model output. The final response fields must be reconciled with the Flutter entities and the final inference script before implementation.

**Weekly prediction requirements:**

1. The model predicts weekly LST, not daily LST.
2. The inference layer must use the exact feature names and order expected by the trained artifact: `latitude`, `longitude`, `ndvi`, `ndbi`, `aqua_share`, `doy_sin`, and `doy_cos`.
3. The offset correction must follow the ML team's verified inference implementation/metadata.
4. Model loading and inference must use a compatible, pinned Python/library environment. Do not install the model notebook's incompatible package versions into the existing backend `.venv` without a compatibility plan.
5. SHAP/TreeExplainer is not currently available. Until implemented and validated, do not label factor contributions as SHAP and set `explanation_available` to `false` in the target weekly response.
6. The weekly feature refresh/source for future weeks is pending confirmation with the lecturer/ML team. Do not claim that the historical weekly CSV can generate current future-week inputs automatically.

---

## 5. Dataset Version API

**Status:** Implemented and tested
**Method:** `GET`
**Path:** `/v1/dataset-versions/{version_code}`

### Example request

```http
GET /v1/dataset-versions/training_v3_multiyear_2021_2026
```

### Example response — `200 OK`

```json
{
  "version_code": "training_v3_multiyear_2021_2026",
  "source_filename": "UrbanHeat_AI_dataset_training_multiyear_v3(2).csv",
  "period_start": "2021-01-31",
  "period_end": "2026-10-09",
  "row_count": 241048,
  "grid_count": 116,
  "status": "validated"
}
```

---

## 6. Grid Points API

**Status:** Implemented and tested
**Method:** `GET`
**Path:** `/v1/dataset-versions/{version_code}/grid-points`

### Example response — `200 OK`

```json
{
  "version_code": "training_v3_multiyear_2021_2026",
  "total_points": 116,
  "items": [
    {
      "point_id": 65,
      "latitude": -7.947627236008303,
      "longitude": 112.63700433886105
    }
  ]
}
```

The example contains one item for brevity; the current validated dataset returns 116 grid points.

`point_id` is the canonical grid identifier used by the current Hotspots and Area Detail APIs.

---

## 7. Daily Observations API

**Status:** Implemented and tested
**Method:** `GET`
**Path:** `/v1/dataset-versions/{version_code}/observations`

This endpoint returns **daily historical observations**, not weekly ML predictions.

### Query parameters

| Parameter | Type | Required | Default | Constraints / Description |
|---|---|---|---:|---|
| `point_id` | integer | No | — | Filter by grid point; minimum 1. |
| `start_date` | date | No | — | Inclusive start date (`YYYY-MM-DD`). |
| `end_date` | date | No | — | Inclusive end date (`YYYY-MM-DD`). |
| `limit` | integer | No | 100 | Minimum 1, maximum 500. |
| `offset` | integer | No | 0 | Minimum 0; number of records to skip. |

`start_date` must not be later than `end_date`.

### Example request

```http
GET /v1/dataset-versions/training_v3_multiyear_2021_2026/observations?point_id=65&start_date=2026-10-01&end_date=2026-10-09&limit=5&offset=0
```

### Example response — `200 OK`

```json
{
  "version_code": "training_v3_multiyear_2021_2026",
  "returned_count": 5,
  "limit": 5,
  "offset": 0,
  "has_more": true,
  "items": [
    {
      "id": 135062,
      "point_id": 65,
      "observation_date": "2026-10-01",
      "lst_celsius": 31.73,
      "ndvi": 0.220058019063406,
      "ndbi": 0.109497882637628,
      "t2m_max": 33.98,
      "allsky_sfc_sw_dwn": 6.4366,
      "rh2m": 64.48,
      "is_imputed": false,
      "imputation_method": "asli",
      "expected_error_c": 0.0,
      "satellite_source": "Terra",
      "sat_aqua": false,
      "sat_terra": true,
      "composite_start": "2026-09-22",
      "composite_completed_at": "2026-09-30",
      "composite_age_days": 1.0,
      "ndvi_imputed": false,
      "ndbi_imputed": false
    }
  ]
}
```

The example shows one item for brevity. The endpoint returns up to `limit` items and uses `has_more` to indicate whether an additional page is available.

---

## 8. Dashboard and Area APIs

### 8.1 Heat Intensity Summary

**Status:** Implemented and tested
**Method:** `GET`
**Path:** `/v1/heat-intensity/summary`

Returns the arithmetic mean of `lst_celsius` across all 116 grid points for the latest available date with complete grid coverage in the selected eligible dataset version.

The current selection priority is:

1. Latest `active` dataset, if present.
2. Otherwise, latest `validated` dataset.

Draft and archived datasets are not selected. The endpoint currently includes imputed observations in the mean and reports measured/imputed counts separately.

### Example response — `200 OK`

```json
{
  "scope": "CITY_WIDE",
  "area_name": "Kota Malang",
  "lst_celsius": 29.13,
  "intensity_level": "MODERATE",
  "lower_threshold_celsius": 28.0,
  "higher_threshold_celsius": 34.0,
  "scale_min_celsius": 24.0,
  "scale_max_celsius": 40.0,
  "model_version": "observation-mean-v1",
  "source": "observations",
  "is_dummy": false,
  "generated_at": "2026-11-28T11:10:26Z",
  "dataset_version": "training_v3_multiyear_2021_2026",
  "observation_date": "2026-10-09",
  "observation_count": 116,
  "measured_count": 104,
  "imputed_count": 12
}
```

`model_version` here identifies the aggregation method (`observation-mean-v1`), not an ML model. `source: "observations"` and `is_dummy: false` indicate that the result is computed from stored observations.

### 8.2 Hotspots

**Status:** Implemented and tested
**Method:** `GET`
**Path:** `/v1/hotspots`

### Query parameters

| Parameter | Type | Required | Default | Constraints |
|---|---|---|---:|---|
| `limit` | integer | No | 3 | Minimum 1, maximum 50. |

Returns grid points ranked by descending `lst_celsius` for the latest complete observation date in the selected eligible dataset version.

### Example response — `200 OK`

```json
{
  "hotspots": [
    {
      "rank": 1,
      "grid_id": "65",
      "title": "Grid Point 65",
      "district": "Kota Malang",
      "tag": "MODERATE LST",
      "temp_celsius": 30.85,
      "status": "MODERATE HEAT",
      "risk_level": "MODERATE",
      "latitude": -7.947627236008303,
      "longitude": 112.63700433886105
    }
  ],
  "is_dummy": false
}
```

The current `district` value is city-level (`Kota Malang`); actual subdistrict mapping has not been implemented. `grid_id` is the string representation of the numeric `point_id`.

### 8.3 Area Detail

**Status:** Implemented and tested
**Method:** `GET`
**Path:** `/v1/areas/{grid_id}`

`grid_id` must be the numeric `point_id` supplied by Grid Points/Hotspots, represented as a string in the URL (for example, `/v1/areas/65`). Legacy mock IDs such as `MC-204` are no longer valid.

Returns the latest complete-date observation for the requested point. The `indicators` and descriptive `dimensions` are derived from stored observations. Model explanation is not yet available.

### Example response — `200 OK`

```json
{
  "grid_id": "65",
  "indicators": [
    {
      "title": "Land Surface Temperature",
      "subtitle": "Latest complete observation",
      "value": "30.85",
      "value_subtitle": "°C"
    },
    {
      "title": "NDVI (Vegetation Index)",
      "subtitle": "Normalized Difference Vegetation Index",
      "value": "0.275",
      "value_subtitle": null
    }
  ],
  "factors": [],
  "dimensions": [
    {
      "title": "Vegetation Density",
      "subtitle": "NDVI Index: 0.27",
      "badge": "Low Coverage",
      "description": "Sparse vegetation limits shade and evaporative cooling in this area."
    },
    {
      "title": "Built-up Surface",
      "subtitle": "NDBI Index: 0.02",
      "badge": "Low Density",
      "description": "The NDBI value indicates relatively limited built-up surface characteristics."
    }
  ],
  "mitigations": [],
  "is_dummy": false,
  "source": "observations",
  "dataset_version": "training_v3_multiyear_2021_2026",
  "observation_date": "2026-10-09",
  "explanation_available": false
}
```

The response example is abbreviated; the current implementation returns additional indicators including NDBI, weather variables, observation quality, and satellite source. `factors` and `mitigations` are empty until validated model explanations and mitigation mapping are implemented.

---

## 9. Error Response Format

All standardized application errors use this envelope:

```json
{
  "error": {
    "code": "OUT_OF_STUDY_AREA",
    "message": "Lokasi berada di luar area studi UrbanHeat AI."
  }
}
```

| HTTP | Error code | Meaning |
|---:|---|---|
| 422 | `INVALID_INPUT` | Invalid field type, missing required field, or value outside parameter constraints. |
| 422 | `OUT_OF_STUDY_AREA` | Prediction coordinates are outside the study area. |
| 422 | `INVALID_DATE_RANGE` | `start_date` is later than `end_date`. |
| 404 | `DATASET_VERSION_NOT_FOUND` | Requested dataset version does not exist. |
| 404 | `AREA_NOT_FOUND` | Requested grid point does not exist. |
| 503 | `HEAT_INTENSITY_DATA_UNAVAILABLE` | No eligible dataset with a complete observation date was found for the summary. |
| 503 | `HOTSPOTS_DATA_UNAVAILABLE` | No eligible dataset with a complete observation date was found for hotspots. |
| 500 | `INTERNAL_ERROR` | Unexpected server-side error. |

Clients should handle errors based on `code`, rather than displaying the backend `message` without review.

---

## 10. Security and operational notes

- Supabase secret/service credentials must remain in the backend environment and must never be included in Flutter or client-side code.
- The current FastAPI development server is bound to `127.0.0.1`; do not expose it publicly before authentication, authorization, rate limits, and deployment configuration are addressed.
- Health Check currently checks service response only; full dependency/model readiness checks remain future work.
- Dataset-reading endpoints use the backend Supabase client. Do not expose privileged credentials to clients.
- Do not activate the `validated` dataset solely for API integration testing.

---

## 11. Pending decisions before weekly ML production integration

1. Confirm the final weekly period convention and whether the request uses `week_start` (recommended) or another explicit week identifier.
2. Confirm how fresh NDVI/NDBI and other required inference features will be generated for future weeks.
3. Confirm the final weekly prediction response fields against Flutter entities.
4. Pin a compatible Python and ML dependency environment for loading the `.joblib` artifact; keep it isolated from the existing backend environment until compatibility is tested.
5. Implement and validate SHAP/TreeExplainer, or explicitly keep `explanation_available: false` until available.
6. Decide whether weekly predictions are stored in a dedicated weekly prediction table or generated on demand. Do not mix weekly predictions into the daily `urban_heat_observations` table.
7. Obtain and document the complete model evaluation report (MAE, RMSE, R², and any per-district metrics) before describing model performance as verified.

---

**Contract status:** Daily observation/data APIs and current dummy prediction endpoint have been implemented and regression-tested. Weekly ML prediction is the intended product behavior, but its production request/response contract and inference pipeline remain pending implementation and team confirmation.
