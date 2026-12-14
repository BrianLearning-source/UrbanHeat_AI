# Candidate ML Dataset Validation Report

**Status:** Read-only structural/range report; no records were changed or filtered.
**Target unit:** UNKNOWN. `lst_celsius` is a column label, not verified unit evidence.
**Source provenance / QA:** UNKNOWN for these rows; this report does not assign provider identity or quality status.

## Dataset identity

- File: `D:\android studio\PBL3\UrbanHeat_AI\ML2\malang_urbanheat_dataset_with_road_density_1year.csv`
- SHA-256: `5867b76ff23e78a5721432099f88dcd9d8d6bf6d82aa21af9ed55cb251b6b70b`
- Rows: 15489
- Columns: `observation_date`, `point_id`, `longitude`, `latitude`, `lst_celsius`, `observation_count`, `satellites`, `elevation_m`, `landcover_class`, `precipitation`, `ndvi_mean`, `builtup_pct`, `road_length_km`, `road_density_km_per_km2`
- Date coverage: 2025-10-13 through 2026-10-09 (198 distinct parsed dates)
- Distinct coordinate pairs: 116
- Duplicate `(point_id, observation_date)` keys: 0
- Duplicate key examples: None
- Missing point IDs: 0
- Missing observation dates: 0
- Invalid observation dates: 0
- Invalid date examples (CSV row, point_id, raw date): None
- Rows with missing coordinates: 0
- Rows with invalid/non-finite/out-of-range coordinates: 0
- Coordinate issue examples (CSV row, latitude, longitude, issue): None
- Duplicate dates are normalized to their stated ISO calendar date before key comparison.
- Missing or non-finite target values: 0

## Target distribution

These values summarize the numeric `lst_celsius` field as stored; no Celsius
interpretation or scientific validity is implied.

| Statistic | Stored numeric value |
|---|---:|
| Minimum | 1.910000 |
| 1st percentile (linear interpolation) | 22.507600 |
| Median | 29.220000 |
| Mean | 29.158935 |
| 99th percentile (linear interpolation) | 35.592400 |
| Maximum | 37.550000 |

## Values below 10 (review flag only)

Found **6** records below the review threshold. All remain present in the source dataset. The threshold is a screening flag, not a QA rule; no value is deleted, corrected, or classified as erroneous here.

| CSV row | `point_id` | `observation_date` | Latitude | Longitude | Stored target value |
|---:|---:|---|---:|---:|---:|
| 3203 | 108 | 2026-05-02 | -8.028857822846536 | 112.67361381736788 | 7.61000000000001 |
| 4003 | 38 | 2026-05-14 | -7.929614405204376 | 112.61879426184552 | 1.91000000000003 |
| 4194 | 40 | 2026-05-22 | -8.029039820965627 | 112.62825718403396 | 7.65000000000003 |
| 4195 | 41 | 2026-05-22 | -8.019997953587062 | 112.6282211874322 | 7.65000000000003 |
| 4198 | 56 | 2026-05-22 | -8.029003820917051 | 112.6373285954094 | 7.65000000000003 |
| 4201 | 71 | 2026-05-22 | -8.028967621076335 | 112.64639996466362 | 7.65000000000003 |

## Interpretation and next gate

- **VERIFIED:** row values, keys, dates, and checksum describe this local CSV snapshot only.
- **UNKNOWN:** whether the stored target values are physically valid LST or in Celsius; original product lineage, raw values, QA flags, and processing evidence are not present in this file.
- The six low values must remain in the dataset unless the ML/data owner supplies a documented, predeclared eligibility rule and source evidence. Report sensitivity to any later exclusion rather than silently filtering.
- This report does not authorize or perform model training.
