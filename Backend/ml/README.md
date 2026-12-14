# ML experiment infrastructure

This package provides reusable utilities and a controlled experiment runner.
The ML2 `lst_celsius` physical unit and source provenance remain **UNKNOWN**.
The runner is only for exploratory numeric-label comparisons; it cannot support
Celsius-accuracy, verified-LST, or physical-calibration claims.

## Contract

- Candidate dataset and SHA-256 are recorded in `experiment_config.json`.
- The target field is `lst_celsius`, but its unit and lineage are deliberately
  not asserted.
- `build_feature_frame` uses only latitude, longitude, and calendar values
  derived from `observation_date`. NDVI/NDBI, precipitation, and road-density
  features are excluded pending provenance and inference-availability evidence.
- `validate_unique_observations` rejects repeated point/date records before
  either split. Spatial holdout groups coordinate pairs; chronological holdout
  keeps every row for a date together and reserves the latest distinct dates.
- `spatial_block` uses a fixed-origin latitude/longitude grid. Its default cell
  width is `0.02` degrees (about 2.2 km at Malang's latitude, with longitude
  width varying by latitude). It keeps whole cells on one side, but adjacent
  cells may cross the split; this does not establish spatial independence.
- All three candidates receive the same training/test row assignment. Their
  features are fixed in advance: baseline location/month medians; model
  candidates use latitude, longitude, and cyclic calendar features.
- Fit a candidate `Pipeline` only on the split's training indices. The median
  imputer and optional scaler are inside the pipeline and therefore learn
  statistics from its training rows only.
- The historical baseline uses training-only location/month medians, then
  training-only month and global median fallbacks.
- `evaluate_regression` reports MAE, RMSE, R2, and signed bias
  (`predicted - observed`).
- No physical calibration method is called. The runner does not save fitted
  estimator artifacts and refuses to overwrite an existing output directory.

## Dataset validation

From the repository root, regenerate the read-only structural report:

```powershell
python -m Backend.ml.dataset_validation
```

The report lists all target values below 10 as review items. It does not
remove, alter, or classify them as invalid and does not infer a temperature
unit or source QA.

## Exploratory experiment runner

From the repository root, an explicit run on the candidate dataset can be
started with:

```powershell
python -m Backend.ml.runner --split chronological
```

Choose `--split spatial` for coordinate-group holdout or `--split spatial_block`
for deterministic grid blocks. For the block split, `--block-size-degrees`
defaults to `0.02`. `--dataset`, `--test-size`, `--random-state`, and
`--output-dir` can also be supplied. An explicitly supplied output directory
must not already exist. By default, output goes to a timestamped subdirectory
of `Backend/ml/experiment_outputs/`.

The runner reads every observation, rejects missing/invalid required inputs
instead of filtering rows, and retains suspicious target values. Its output
directory contains:

- `predictions.csv` — one row per held-out observation with all candidate
  predictions, the stored numeric label, split row index, and explicit
  `UNKNOWN` target-unit marker.
- `metrics.json` — MAE, RMSE, R2, and prediction bias for the shared test rows.
- `metadata.json` — dataset checksum, feature/target definitions, split
  configuration, library versions, model settings, and explicit exploratory
  status and calibration boundary.

All metrics are for stored numeric labels with unit **UNKNOWN**; they must not
be described as Celsius accuracy. Outputs contain no saved model artifact.
The candidate dataset experiment has not been run as part of this preparation.

## Tests

With the optional dependencies in `requirements.txt` installed:

```powershell
python -m unittest Backend.ml.tests.test_ml_utilities -v
$env:PYTHONPATH = "Backend"
python -m unittest discover -s Backend\tests -v
```

The tests exercise split isolation and determinism, duplicate/date
normalization, block separation, fold-local preprocessing, training-only
baseline statistics, held-out-label isolation, runner output contracts,
metrics, and dataset-reporting behavior. Runner fit/predict tests use temporary
test fixtures, not the ML1/ML2 source datasets.
