# UrbanHeat AI ML Dataset Reconciliation

**Audit date:** 2026-11-10 | **Repository context:** `feat/temperature-calibration`, commit `1d9e701`
**Scope:** Read-only inspection of local ML1/ML2 CSVs, notebooks, model metrics/metadata, existing audit/design documents, validation/calibration contracts, and the checked-in Supabase schema reconstruction. No model was trained or loaded; no live Supabase data was accessed.

## 1. Executive summary

- **VERIFIED — local files are internally related.** ML2's 19,255 pass-level LST rows group to 15,489 point/date values. Their arithmetic mean matches every `lst_celsius` value in the ML2 merged table to CSV floating-point precision. The ML2 merged LST values also match all 15,489 rows in ML1's `malang_lst_ndbi_ndvi.csv`. This establishes consistency between local files, not their original satellite source.
- **VERIFIED — ML1 has multiple dataset cuts.** `malang_lst_ml_candidate.csv` is a 15,483-row subset of the 15,489-row merged data: the six omitted rows are all below 10 °C, and two dates represented only by those rows disappear. The Train 2 complete-case file has 15,385 rows; its 104 omitted rows are exactly those with missing NDVI/NDBI. Neither filter establishes that omitted temperatures are invalid.
- **Targets differ.** ML1 Train 1 and Train 2 predict an absolute-LST-labelled `lst_celsius`/`lst_target_celsius` field. ML2's saved model predicts a same-date, same-satellite city-relative anomaly, not absolute LST. The ML2 combined daily `lst_celsius` table is a distinct, absolute-LST-labelled candidate target.
- **Source provenance and units remain unverified.** ML2's notebook documents MODIS Terra/Aqua product names, version, band, QA bit rules, scale conversion, and export procedure. The local CSVs contain no granule IDs, raw QA values, source manifests, or row-level source identifiers. ML1's notebook says values are already Celsius and does not convert them. Neither notebook verifies the source identity or unit of the actual local rows.
- **Supabase is separate.** Only a reconstructed migration and code reads were inspected. No rows from `malang_climate_pilot` or `urban_heat_data` were available, so neither local ML dataset can be linked to Supabase.
- **Candidate for the next exploratory absolute-LST experiment:** use `ML2/malang_urbanheat_dataset_with_road_density_1year.csv` as the frozen base table, paired with `ML2/malang_lst_terra_aqua_1year.csv` as its local upstream consistency check. It retains all 15,489 point/date values and has a demonstrable row/value relationship to the pass-level file. For an initial controlled comparison, restrict features to location/calendar inputs; do not use full-period composites or unverified covariates until their provenance and prediction-time availability are established. This is a candidate for exploratory prediction only, not calibration or a verified scientific accuracy claim.

## 2. Evidence labels and method

- **VERIFIED** — directly measured from local file contents, notebook source, repository code, or checked-in SQL. It does not prove external data provenance or live database state.
- **DOCUMENTED** — stated in notebook prose/code, metadata, or existing reports, but not verified against original provider records or independently rerun.
- **UNKNOWN** — evidence is insufficient to establish the claim.

CSV summaries were computed locally without editing the files. Exact duplicate rows were counted; observation duplicates were checked on the available point/date/pass key. Local tables were also compared on point/date keys and LST values. Notebook JSON source was inspected; notebook cells were not executed. Metrics and metadata were read as files. Joblib/model artifacts were not deserialized.

## 3. CSV inventory and coverage

### ML1

| File | Rows | Columns | Date range / distinct dates | Coordinates | Missing cells | Exact duplicate rows |
|---|---:|---|---|---|---:|---:|
| `malang_lst_ml_candidate.csv` | 15,483 | `observation_date, point_id, longitude, latitude, lst_celsius, observation_count, satellites, year, month, day_of_year, day_of_week, lst_target_celsius` | 2025-10-13–2026-10-09 / 196 | 116 unique; present on all rows | 0 | 0 |
| `malang_lst_ndbi_ndvi.csv` | 15,489 | `observation_date, point_id, longitude, latitude, lst_celsius, observation_count, satellites, ndvi, ndbi` | 2025-10-13–2026-10-09 / 198 | 116 unique; present on all rows | 208: 104 `ndvi`, 104 `ndbi` | 0 |
| `malang_lst_review_with_flags.csv` | 15,489 | `observation_date, point_id, longitude, latitude, lst_celsius, observation_count, satellites, year, month, day_of_year, day_of_week, quality_review_flag` | 2025-10-13–2026-10-09 / 198 | 116 unique; present on all rows | 0 | 0 |
| `UrbanHeat_AI_dataset_training_candidate.csv` | 15,385 | `observation_date, point_id, longitude, latitude, lst_celsius, observation_count, satellites, ndvi, ndbi, year, month, day_of_year, day_of_week, lst_review_flag` | 2025-10-13–2026-10-08 / 197 | 116 unique; present on all rows | 0 | 0 |
| `urbanheat_ai_ml_results (1).csv` | 2 | `feature_set, model, features, n_train, n_test, MAE, RMSE, R2` | — | — | 0 | 0 |
| `urbanheat_ai_train1_metrics.csv` | 3 | `model, MAE, RMSE, R2` | — | — | 0 | 0 |
| `urbanheat_ai_train1_test_predictions.csv` | 3,840 | `observation_date, actual_lst, predicted_lst, error, absolute_error` | 2026-08-26–2026-10-09 / 40 | Not included | 0 | 0 |
| `urbanheat_ai_train1_train2_comparison (1).csv` | 2 | `experiment, train_rows, test_rows, MAE, RMSE, R2` | — | — | 0 | 0 |
| `urbanheat_ai_train2_metrics.csv` | 6 | `feature_set, model, n_features, n_train, n_test, cutoff_date, MAE_C, RMSE_C, R2` | cutoff 2026-08-25 | — | 0 | 0 |
| `urbanheat_ai_train2_predictions.csv` | 23,112 | `observation_date, point_id, latitude, longitude, lst_celsius, feature_set, model, predicted_lst_celsius, error_celsius` | 2026-08-25–2026-10-08 / 40 | 116 unique; present on all rows | 0 | 0 |
| `urbanheat_ai_train2_revised_metrics.csv` | 6 | `feature_set, model, n_features, n_train, n_test, cutoff_date, MAE_C, RMSE_C, R2` | cutoff 2026-08-21 | — | 0 | 0 |
| `urbanheat_ai_train2_revised_predictions.csv` | 25,158 | `observation_date, point_id, latitude, longitude, lst_celsius, feature_set, model, predicted_lst_celsius, error_celsius` | 2026-08-21–2026-10-08 / 43 | 116 unique; present on all rows | 0 | 0 |

### ML2

| File | Rows | Columns | Date range / distinct dates | Coordinates | Missing cells | Exact duplicate rows |
|---|---:|---|---|---|---:|---:|
| `kota_malang_grid_1km.csv` | 116 | `point_id, longitude, latitude` | — | 116 unique; present on all rows | 0 | 0 |
| `malang_lst_terra_aqua_1year.csv` | 19,255 | `observation_date, point_id, longitude, latitude, lst_celsius, satellite` | 2025-10-13–2026-10-09 / 198 | 116 unique; present on all rows | 0 | 0 |
| `malang_precipitation_daily.csv` | 40,832 | `observation_date, point_id, longitude, latitude, precipitation` | 2025-10-13–2026-09-30 / 352 | 116 unique; present on all rows | 0 | 0 |
| `malang_urbanheat_dataset_with_road_density_1year.csv` | 15,489 | `observation_date, point_id, longitude, latitude, lst_celsius, observation_count, satellites, elevation_m, landcover_class, precipitation, ndvi_mean, builtup_pct, road_length_km, road_density_km_per_km2` | 2025-10-13–2026-10-09 / 198 | 116 unique; present on all rows | 915 `precipitation` | 0 |
| `model_final/model_comparison.csv` | 4 | `Model, MAE, RMSE, R2, R2_random_split, R2_per_lipatan, R2_rata2_lipatan, selisih_random_vs_spasial` | — | — | 0 | 0 |

**Coverage and duplicate notes**

- **VERIFIED:** ML1/ML2 observation tables cover 116 distinct coordinate pairs, with longitude 112.5735–112.6916 and latitude -8.0471–-7.9115. These numeric coordinate ranges do not establish an EPSG/CRS for each CSV.
- **VERIFIED:** ML1/ML2 LST observation tables have no exact duplicate rows and no duplicates on `(point_id, observation_date, satellite[s])` where that key exists. ML2's daily merged target has no duplicate `(point_id, observation_date)` keys.
- **VERIFIED:** ML1 Train 2 prediction files repeat point/date rows across different model/feature-set outputs. Those are multiple predictions for the same held-out observations, not duplicate source observations; include model and feature-set identity when treating them as predictions.
- **VERIFIED:** ML2's daily precipitation file has no blank cells itself, but its date coverage does not align with every LST point/date; the merged table therefore has 915 missing precipitation entries.
- **VERIFIED:** the point/date tables have 198 distinct dates in a roughly one-year interval, not a complete daily panel. Missing cloudy/filtered observations and acquisition coverage are not represented with original QA values in these CSVs.
- The `ML2/__MACOSX/` `._*` files are AppleDouble sidecars, not additional tabular datasets; they were excluded from CSV row counts.

## 4. Local dataset reconciliation

| Comparison | Verified result | Interpretation |
|---|---|---|
| ML2 pass-level LST → ML2 daily table | 19,255 rows from 12,276 Terra and 6,979 Aqua records collapse to 15,489 unique point/date keys. There are 3,766 point/date keys with two passes. The mean of available pass values matches all 15,489 merged `lst_celsius` values to floating-point serialization precision. | **VERIFIED** local transformation consistency with the notebook's described daily aggregation. Not proof that the input CSV was exported from the named MODIS collections. |
| ML2 daily table → ML1 `malang_lst_ndbi_ndvi.csv` | Same 15,489 point/date keys; all `lst_celsius` values match exactly to floating-point precision. | **VERIFIED** local data overlap. The two files are not independent datasets or independent validation sources. |
| ML2 daily table → ML1 `malang_lst_ml_candidate.csv` | ML1 has 15,483 matching keys/values and omits six rows. All six omitted rows have `lst_celsius < 10` (1.91–7.65 °C); dates represented only by those rows are absent from this ML1 file. `lst_target_celsius` equals `lst_celsius` on all 15,483 rows. | **VERIFIED** target duplication and row filtering. The low values are suspicious and flagged for review, but are not proven erroneous; dropping them may bias training/evaluation. |
| ML1 full NDVI/NDBI table → ML1 Train 2 candidate | The 15,385-row candidate is a subset of the 15,489-row table; its 104 omitted point/date rows are precisely those with missing NDVI and NDBI. It retains the six sub-10 °C values with review flags. | **VERIFIED** complete-case feature selection explains this row-count difference. It is not evidence that the omitted LST records are invalid. |
| ML1/ML2 tables → Supabase | No database rows, export, content checksum, stable shared record ID, or documented import mapping was inspected or found. | **UNKNOWN / no link established.** Similar place/date/value labels are not enough to map local files to either table. |

## 5. Target, evaluation, and provenance reconciliation

### Targets and existing results

| Artifact/experiment | Target and support | Existing evaluation status |
|---|---|---|
| ML1 Train 1 | Notebook selects `lst_target_celsius` when present, otherwise `lst_celsius`. The two columns are identical in the local candidate CSV. Both are **absolute-LST-labelled** point/date values. | Chronological holdout at later dates, with the same 116 locations on both sides. Historical metrics are documented; separate result files have slightly different RF scores and no run manifest resolves the difference. |
| ML1 Train 2 | `lst_celsius`, **absolute-LST-labelled**. Adds NDVI/NDBI to location/time features. | Chronological holdouts at 2026-08-25 and revised 2026-08-21; result sets differ materially. The notebook's repeated-index-pair cutoff check is only a proxy because actual composite start/end dates are absent. It does not test unseen locations. |
| ML2 final model | `lst_anom = LST - median city LST for the same date and satellite`; after computing pass anomalies, the notebook averages them by point/date. This is a **relative anomaly**, not absolute LST. | Metadata and comparison CSV report spatial-block OOF R² 0.5281, RMSE 0.8682 °C, MAE 0.6494 °C for Linear Regression using `ndvi_mean`. These are **DOCUMENTED historical results**, not independently reproduced. Target group medians and cleaning/filtering are computed before spatial folds, so held-out target information may affect the reported estimate. |
| ML2 merged daily dataset | Contains `lst_celsius`, the mean of valid Terra/Aqua values for each point/date, plus covariates. It is an **absolute-LST-labelled candidate target**, distinct from the final anomaly model target. | The merged CSV is not itself a model result. Its value/unit/source lineage remains unverified. |

The ML1 Train 1 metrics file reports RF MAE 1.6205, RMSE 2.1138, R² -0.0131; a separate results CSV reports 1.6215, 2.1169, -0.0161. ML1 Train 2's Gradient Boosting + NDVI/NDBI metrics differ between cutoffs: at 2026-08-25, MAE 1.4361, RMSE 1.8771, R² 0.1951; at 2026-08-21, MAE 1.6757, RMSE 2.2122, R² -0.1575. A distinct comparison file reports different values for a same-cutoff two-configuration comparison. All are saved/documented results, not independently rerun here; they must not be ranked against ML2 anomaly results.

### ML2 Terra/Aqua workflow evidence

- **DOCUMENTED in notebook source:** Earth Engine collection names `MODIS/061/MOD11A1` (Terra) and `MODIS/061/MYD11A1` (Aqua); `LST_Day_1km`; code filters `QC_Day` bits (0–1 ≤ 1, 2–3 = 0, 6–7 ≤ 2) and positive raw values; code applies `raw * 0.02 - 273.15` and exports date, point, coordinates, Celsius-labelled LST and satellite. Notebook describes a 1 km point-grid extraction and cites NASA LP DAAC.
- **VERIFIED in notebook source:** pass observations are grouped by observation date and point, averaging available pass values while retaining count and satellite labels. The actual merged file values agree with that operation.
- **UNKNOWN:** whether the local pass-level CSV is the output of this notebook run. The notebook skips re-export when a local file exists; no Earth Engine task receipt, export manifest, original granule, raw encoded value, QA output, checksum, per-row granule ID, or archived provider metadata establishes provenance.
- **DOCUMENTED, not independently validated:** ML2 notebook's MODIS product/version, band, resolution, scale and QA code. The local pass-level CSV is already Celsius-labelled and does not retain `QC_Day`, source raw values, timestamps with overpass time, CRS/grid footprint, or QA disposition. Its values matching the merged output verifies internal arithmetic/consistency, not provider semantics or correctness of the QA/scale interpretation.
- **DOCUMENTED in ML1 Train 1 notebook:** the input values are already Celsius and no product scale conversion is performed. **UNKNOWN:** actual unit and source lineage of the candidate CSV. ML1 Train 2 likewise treats the `lst_celsius` column as its target.
- **UNKNOWN:** no original MODIS provider files, validated unit catalog, granule lineage, independent surface-radiometry data, or matching reference observations were identified in the inspected local artifacts.

### Coordinate/time/data quality findings

- **VERIFIED:** all LST point/date files have nonmissing coordinates and temperatures. The ML1/ML2 shared LST values range 1.91–37.55 under columns named `lst_celsius`; column naming and range do not prove units.
- **VERIFIED:** six LST values are below 10 °C and are marked for review in ML1 files. ML1 Train 1 drops those six; the ML1 Train 2 complete-case table retains/flags them. No source QA evidence determines whether they are valid.
- **VERIFIED:** local CSV dates are calendar dates with no time-of-day or timezone. Pass labels distinguish Terra/Aqua, but no actual acquisition timestamp or source-granule identity is stored.
- **VERIFIED:** ML2 notebook documents a 1 km grid workflow, initially built in EPSG:32749 and exported to geographic coordinates; the ML2 LST CSV itself contains no CRS or footprint fields. This does not establish a pixel-level match to a reference.
- **DOCUMENTED in ML2 notebook:** NDVI is a study-period Sentinel-2 median composite and several other static/context fields are computed over stated periods/supports. Their exact local source lineage and availability at each historical prediction origin are **UNKNOWN**. Do not use future-window/full-period features in a chronological experiment until availability is verified.

## 6. Supabase schema compatibility

Only the migration reconstruction and repository documentation/code references were inspected. No connection or row query was made. The migration explicitly says it is not reconciled with remote migration history and recreates schema objects, not production data.

| Declared table | Fields in the checked-in migration | Compatibility observations |
|---|---|---|
| `malang_climate_pilot` | `id`, `date date`, `latitude`, `longitude`, `lst`, `ndvi`, `ndbi`, `created_at timestamptz` | No source/product/version/band, native unit/scale, QA, processing version, source observation ID, or acquisition timestamp is declared. `created_at` is insertion time; `date` is date-only. |
| `urban_heat_data` | `id`, `NDVI`, `NDBI`, `LST_Celsius`, `.geo`, `geom geometry(Point, 4326)`, `created_at timestamptz` | `LST_Celsius` is a column name, not unit evidence. The declared SRID on `geom` does not verify row values or source footprints. No acquisition time or source/QA lineage is declared. |

**VERIFIED in repository code/documentation:** Flutter reads `id,date,latitude,longitude,lst,ndvi` from `malang_climate_pilot`; `urban_heat_data` has no identified reader in the audited code. Backend database code creates a Supabase client but does not load either table into the calibration pipeline. **UNKNOWN:** remote schema, row counts, table content, semantics, and whether either local ML dataset was imported. Do not map the local ML data to these tables without a reviewed export and stable source-to-row evidence.

The calibration contracts require substantially more than the declared tables/local CSVs currently provide: product/version/band and temperature unit/scale, QA and processing metadata, stable source dataset/observation IDs, timezone-aware observation time, documented measurand, compatible spatial footprint, and—for calibration—an independent reference source and independence basis. The validator uses a caller-supplied product catalog; it does not infer a product from column names.

## 7. Recommended experiment dataset

**Provisional choice: ML2 `malang_urbanheat_dataset_with_road_density_1year.csv` as the next exploratory absolute-LST experiment's frozen base table**, with `malang_lst_terra_aqua_1year.csv` retained as a local consistency/source-support file.

Reasons:

1. It has 15,489 point/date rows across 116 coordinates and 198 dates, includes an absolute-LST-labelled target, and preserves all six low-value rows rather than silently excluding them.
2. Its target values are exactly accounted for by the available pass-level file's point/date averaging, and the same values appear in the full ML1 NDVI/NDBI source table. This is the strongest local reproducibility link found.
3. It includes `observation_count` and pass composition for audit context. Treat these as support/availability metadata, not model predictors, unless a prediction-time use is explicitly justified.
4. It has 915 missing precipitation cells. If precipitation is not used as a feature, these need not remove target rows; if used, document coverage and fit any imputer on training partitions only.
5. To minimize unsupported features and temporal leakage, start with location/calendar predictors only. Hold out NDVI/NDBI, full-period composites, built-up/land-cover/road features, and precipitation until source/version, support, date window, publication latency, and inference availability are evidenced.

This recommendation is **not** a finding that ML2 has verified satellite observations or is calibration-ready. If the experiment's immediate goal is exact replication of ML1 Train 1 rather than a new target snapshot, use `malang_lst_ml_candidate.csv` as the historical input and explicitly report its six target-based exclusions and two-date coverage loss. Neither choice should be described as a validated Celsius dataset until the ML team confirms the target's unit and source lineage.

## 8. Blockers by objective

| Issue | Calibration/readiness impact | Prediction-experiment impact |
|---|---|---|
| No independent, direct surface-temperature reference records | **BLOCKS** calibration pair readiness and accuracy/bias claims against ground truth. Air temperature is not a substitute. | Does not block an exploratory supervised fit to satellite-labelled targets; it does block claiming ground-truth accuracy. |
| Original product/granule identity, authoritative units/scale, QA provenance and row lineage absent | **BLOCKS** verification that satellite records are eligible/comparable calibration observations. | Allows only clearly labelled exploratory work; blocks scientifically defensible absolute-LST claims and transfer of conclusions to a verified product. |
| Date-only observations; no timezone-aware acquisition time or stable source observation ID | **BLOCKS** pipeline's reliable temporal collocation and duplicate/source identity checks. | Allows date-level temporal experiments only, if the prediction task is explicitly date-supported; blocks overpass-level forecasting/collocation and detailed temporal leakage assurance. |
| No documented shared footprint/CRS support or independent-source basis | **BLOCKS** satellite/reference matching. | Limits geographic transfer and makes pixel/site interpretation uncertain; does not prevent code-path experiments with explicit caveats. |
| No live Supabase snapshot or mapping to local artifacts | **BLOCKS** any claim that existing Supabase rows are calibration-ready. | Does not prevent separate local-file experiments; blocks claims that the experiment reflects backend/production data. |
| Low-value LST observations and ML1 row filtering differences | Not alone a calibration blocker; each record requires source QA/eligibility evidence before matching. | Requires frozen target eligibility policy and sensitivity reporting; dropping target-tail values can bias the experiment. |
| Missing precipitation and undocumented covariate availability/compositing windows | Not inherently a calibration blocker for LST/reference pairs. | Blocks use of affected features in corresponding folds unless missingness and historical availability are handled without leakage. |
| Existing splits/metrics are not reconciled; spatial/temporal leakage safeguards incomplete | Does not replace or satisfy calibration evidence requirements. | Blocks model-selection claims from the existing scores; new leakage-safe splits, fold-local preprocessing/baselines, and reconciled runs are required. |

## 9. Questions for the ML and project teams

1. Is the ML2 pass-level CSV the exact output of the notebook's Earth Engine export? Provide task/run ID, export manifest, acquisition/product metadata, granule lineage and file checksum.
2. Confirm per-row product, pass, `LST_Day_1km` band, raw-vs-scaled state, actual unit, scale/offset, QA disposition, and acquisition-time convention. Can original raw values and QA flags be recovered?
3. Why were the six sub-10 °C values removed from the ML1 Train 1 candidate while retained/flagged in Train 2? What evidence, if any, validates or rejects each observation?
4. Are ML1 Train 1, Train 2 and ML2 generated from the same authoritative source and processing run? Explain the six-row and 104-row differences, and provide snapshot IDs/checksums and run manifests.
5. Is `lst_celsius` the project-approved absolute LST target or a derived/averaged target? Should Terra/Aqua remain separate, or is their point/date average the intended prediction support?
6. Provide the exact static and dynamic covariate source versions, compositing start/end dates, spatial supports, and publication/availability dates. Which features exist at the intended prediction origin?
7. Can a reviewed, access-approved Supabase schema/data snapshot establish whether either local dataset was imported? What stable identifiers and timestamp fields survive ingestion?
8. Are independent ground-based surface-radiometry observations available, with sensor/calibration/uncertainty, timestamp/timezone, coordinates, footprint, units, and source independence evidence?
9. Which objective is intended next: future prediction at known locations, transfer to unseen areas, or both? Confirm spatial blocks/buffers, temporal horizon/embargo, and acceptable error criteria before evaluation.

## 10. Exact resources inspected

### ML1 and ML2 CSV files

- `ML1/malang_lst_ml_candidate.csv`
- `ML1/malang_lst_ndbi_ndvi.csv`
- `ML1/malang_lst_review_with_flags.csv`
- `ML1/UrbanHeat_AI_dataset_training_candidate.csv`
- `ML1/urbanheat_ai_ml_results (1).csv`
- `ML1/urbanheat_ai_train1_metrics.csv`
- `ML1/urbanheat_ai_train1_test_predictions.csv`
- `ML1/urbanheat_ai_train1_train2_comparison (1).csv`
- `ML1/urbanheat_ai_train2_metrics.csv`
- `ML1/urbanheat_ai_train2_predictions.csv`
- `ML1/urbanheat_ai_train2_revised_metrics.csv`
- `ML1/urbanheat_ai_train2_revised_predictions.csv`
- `ML2/kota_malang_grid_1km.csv`
- `ML2/malang_lst_terra_aqua_1year.csv`
- `ML2/malang_precipitation_daily.csv`
- `ML2/malang_urbanheat_dataset_with_road_density_1year.csv`
- `ML2/model_final/model_comparison.csv`
- `ML2/model_final/model_metadata.json`

### Notebooks and existing documentation

- `ML1/UrbanHeatAI_Train1_Baseline.ipynb`
- `ML1/UrbanHeatAI_Train2(2)_LST_NDVI_NDBI.ipynb`
- `ML2/UrbanHeatAI_Pipeline-2.ipynb`
- `Backend/docs/DATA_PROVENANCE_AUDIT.md`
- `Backend/docs/DATA_ACQUISITION_REQUIREMENTS.md`
- `Backend/docs/ML_MODEL_SELECTION_AUDIT.md`
- `Backend/docs/ML_EXPERIMENT_DESIGN.md`

### Contracts and schema reference

- `Backend/temperature_validation.py`
- `Backend/calibration_pipeline.py`
- `supabase/migrations/20261027110000_baseline_public_schema.sql`
- `Frontend/lib/features/urban_heat/data/repositories/supabase_heatmap_repository.dart` (read fields as already documented in the provenance audit)

No Supabase connection or query was made. No CSV, notebook, application code, schema, model artifact, or Git history was modified. The only intended file change for this task is this reconciliation report.
