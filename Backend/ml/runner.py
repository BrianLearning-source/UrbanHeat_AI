"""Run marked exploratory numeric-label comparisons on a local CSV snapshot."""

from __future__ import annotations

import argparse
import hashlib
import io
import json
import platform
from dataclasses import dataclass
from datetime import datetime, timezone
from pathlib import Path
from typing import Sequence

import numpy as np
import pandas as pd
import sklearn

from .dataset_validation import DEFAULT_DATASET, SUSPICIOUS_THRESHOLD
from .evaluation import evaluate_regression
from .features import (
    BASELINE_FEATURE_COLUMNS,
    MODEL_FEATURE_COLUMNS,
    build_feature_frame,
)
from .models import HistoricalClimatologyRegressor, build_estimators
from .splits import (
    DataSplit,
    make_chronological_holdout,
    make_spatial_block_holdout,
    make_spatial_holdout,
    validate_unique_observations,
)


EXPERIMENT_STATUS = "EXPLORATORY_NUMERIC_LABEL_ONLY"
TARGET_COLUMN = "lst_celsius"
TARGET_UNIT = "UNKNOWN"
SOURCE_PROVENANCE = "UNKNOWN"
DEFAULT_OUTPUT_ROOT = Path(__file__).resolve().parent / "experiment_outputs"
SPLIT_STRATEGIES = ("spatial", "spatial_block", "chronological")


@dataclass(frozen=True)
class ExperimentResult:
    output_directory: Path
    dataset_sha256: str
    split_strategy: str
    train_rows: int
    test_rows: int
    metrics: dict[str, dict[str, float]]


def create_split(
    observations: pd.DataFrame,
    *,
    strategy: str,
    test_size: float = 0.2,
    random_state: int = 42,
    block_size_degrees: float = 0.02,
) -> DataSplit:
    """Create one reproducible holdout assignment for all candidates."""
    if strategy == "spatial":
        return make_spatial_holdout(
            observations,
            test_size=test_size,
            random_state=random_state,
        )
    if strategy == "spatial_block":
        return make_spatial_block_holdout(
            observations,
            test_size=test_size,
            random_state=random_state,
            block_size_degrees=block_size_degrees,
        )
    if strategy == "chronological":
        return make_chronological_holdout(
            observations,
            test_size=test_size,
        )
    raise ValueError(f"Unsupported split strategy {strategy!r}.")


def fit_predict_candidates(
    features: pd.DataFrame,
    target: Sequence[float] | np.ndarray,
    split: DataSplit,
    *,
    random_state: int = 42,
) -> tuple[dict[str, np.ndarray], tuple[str, ...]]:
    """Fit all candidates on the same training rows and predict shared test rows."""
    values = np.asarray(target, dtype=float)
    if values.ndim != 1 or len(values) != len(features):
        raise ValueError("Target must be a vector with one value per feature row.")
    if not np.isfinite(values).all():
        raise ValueError("Target values must be finite; rows are never filtered.")
    _validate_split_indices(split, len(features))

    train_indices = list(split.train_indices)
    test_indices = list(split.test_indices)
    if len(test_indices) < 2:
        raise ValueError("At least two held-out rows are required to calculate R2.")

    training_target = values[train_indices]
    test_features = features.iloc[test_indices]
    estimators = build_estimators(random_state=random_state)

    baseline = estimators["historical_climatology"]
    if not isinstance(baseline, HistoricalClimatologyRegressor):
        raise TypeError("Historical baseline factory returned an unexpected model.")
    baseline.fit(
        features.iloc[train_indices].loc[:, list(BASELINE_FEATURE_COLUMNS)],
        training_target,
    )
    baseline_predictions, fallback_levels = baseline.predict_with_fallback(
        test_features.loc[:, list(BASELINE_FEATURE_COLUMNS)]
    )

    predictions: dict[str, np.ndarray] = {
        "historical_climatology": baseline_predictions,
    }
    for model_name in ("linear_regression", "random_forest"):
        estimator = estimators[model_name]
        estimator.fit(
            features.iloc[train_indices].loc[:, list(MODEL_FEATURE_COLUMNS)],
            training_target,
        )
        predictions[model_name] = np.asarray(
            estimator.predict(
                test_features.loc[:, list(MODEL_FEATURE_COLUMNS)]
            ),
            dtype=float,
        )

    if any(len(values) != len(test_indices) for values in predictions.values()):
        raise RuntimeError("Candidate predictions do not share the test-row count.")
    return predictions, fallback_levels


def run_experiment(
    dataset_path: Path = DEFAULT_DATASET,
    *,
    split_strategy: str,
    output_directory: Path | None = None,
    test_size: float = 0.2,
    random_state: int = 42,
    block_size_degrees: float = 0.02,
) -> ExperimentResult:
    """Run a controlled exploratory comparison without saving model artifacts."""
    source_path = dataset_path.resolve()
    payload = source_path.read_bytes()
    dataset_sha256 = hashlib.sha256(payload).hexdigest()
    observations = pd.read_csv(io.BytesIO(payload))
    _require_dataset_columns(observations)
    validate_unique_observations(observations)

    target = pd.to_numeric(observations[TARGET_COLUMN], errors="coerce").to_numpy(
        dtype=float
    )
    if not np.isfinite(target).all():
        raise ValueError(
            f"{TARGET_COLUMN} contains missing or non-finite labels; "
            "the runner will not drop observations."
        )
    features = build_feature_frame(observations)
    split = create_split(
        observations,
        strategy=split_strategy,
        test_size=test_size,
        random_state=random_state,
        block_size_degrees=block_size_degrees,
    )
    output_path = _resolve_output_directory(
        output_directory,
        split_strategy=split.strategy,
    )
    if output_path.exists():
        raise FileExistsError(
            f"Experiment output directory already exists: {output_path}"
        )
    predictions, fallback_levels = fit_predict_candidates(
        features,
        target,
        split,
        random_state=random_state,
    )
    test_indices = list(split.test_indices)
    observed_test = target[test_indices]
    metrics = {
        model_name: evaluate_regression(observed_test, estimate)
        for model_name, estimate in predictions.items()
    }

    metadata = _build_metadata(
        source_path=source_path,
        dataset_sha256=dataset_sha256,
        row_count=len(observations),
        split=split,
        test_size=test_size,
        random_state=random_state,
        block_size_degrees=block_size_degrees,
        suspicious_count=int(np.count_nonzero(target < SUSPICIOUS_THRESHOLD)),
    )
    metrics_document = {
        "status": EXPERIMENT_STATUS,
        "target_unit": TARGET_UNIT,
        "source_provenance": SOURCE_PROVENANCE,
        "metric_unit": "UNKNOWN",
        "interpretation": (
            "Metrics describe prediction of stored numeric labels only; "
            "they are not Celsius-accuracy or physical-calibration results."
        ),
        "dataset_sha256": dataset_sha256,
        "split_strategy": split.strategy,
        "train_rows": len(split.train_indices),
        "test_rows": len(split.test_indices),
        "models": metrics,
    }
    predictions_document = _build_predictions_frame(
        observations=observations,
        target=target,
        split=split,
        predictions=predictions,
        fallback_levels=fallback_levels,
    )
    output_path.mkdir(parents=True, exist_ok=False)
    predictions_document.to_csv(output_path / "predictions.csv", index=False)
    (output_path / "metrics.json").write_text(
        json.dumps(metrics_document, indent=2, sort_keys=True) + "\n",
        encoding="utf-8",
    )
    (output_path / "metadata.json").write_text(
        json.dumps(metadata, indent=2, sort_keys=True) + "\n",
        encoding="utf-8",
    )
    return ExperimentResult(
        output_directory=output_path,
        dataset_sha256=dataset_sha256,
        split_strategy=split.strategy,
        train_rows=len(split.train_indices),
        test_rows=len(split.test_indices),
        metrics=metrics,
    )


def _require_dataset_columns(observations: pd.DataFrame) -> None:
    required = (
        "point_id",
        "observation_date",
        "latitude",
        "longitude",
        TARGET_COLUMN,
    )
    missing = [column for column in required if column not in observations]
    if missing:
        raise ValueError(f"Dataset is missing required columns: {missing}")


def _validate_split_indices(split: DataSplit, row_count: int) -> None:
    train = set(split.train_indices)
    test = set(split.test_indices)
    if (
        not train
        or not test
        or train & test
        or train | test != set(range(row_count))
        or len(train) != len(split.train_indices)
        or len(test) != len(split.test_indices)
    ):
        raise ValueError("Split indices must partition all rows exactly once.")


def _build_predictions_frame(
    *,
    observations: pd.DataFrame,
    target: np.ndarray,
    split: DataSplit,
    predictions: dict[str, np.ndarray],
    fallback_levels: tuple[str, ...],
) -> pd.DataFrame:
    test_indices = list(split.test_indices)
    frame = observations.iloc[test_indices][
        ["point_id", "observation_date", "latitude", "longitude"]
    ].copy()
    frame.insert(0, "row_index", test_indices)
    frame["observed_numeric_label"] = target[test_indices]
    frame["historical_climatology_prediction"] = predictions[
        "historical_climatology"
    ]
    frame["historical_baseline_fallback"] = fallback_levels
    frame["linear_regression_prediction"] = predictions["linear_regression"]
    frame["random_forest_prediction"] = predictions["random_forest"]
    frame["target_unit"] = TARGET_UNIT
    frame["source_provenance"] = SOURCE_PROVENANCE
    frame["result_status"] = EXPERIMENT_STATUS
    return frame


def _build_metadata(
    *,
    source_path: Path,
    dataset_sha256: str,
    row_count: int,
    split: DataSplit,
    test_size: float,
    random_state: int,
    block_size_degrees: float,
    suspicious_count: int,
) -> dict[str, object]:
    return {
        "experiment_id": "absolute-lst-location-calendar-v1",
        "status": EXPERIMENT_STATUS,
        "dataset": {
            "path": str(source_path),
            "sha256": dataset_sha256,
            "rows": row_count,
            "target_column": TARGET_COLUMN,
            "target_definition": (
                "The stored numeric value in the lst_celsius CSV column; "
                "physical measurand and unit are not verified."
            ),
            "target_unit": TARGET_UNIT,
            "source_provenance": SOURCE_PROVENANCE,
            "suspicious_values_below_10_kept": suspicious_count,
            "suspicious_value_threshold": SUSPICIOUS_THRESHOLD,
        },
        "features": {
            "source_columns": [
                "latitude",
                "longitude",
                "observation_date",
            ],
            "candidate_model_features": list(MODEL_FEATURE_COLUMNS),
            "historical_baseline_features": list(BASELINE_FEATURE_COLUMNS),
            "calendar_derivations": {
                "month_sin_cos": "month phase over a 12-month cycle",
                "day_of_year_sin_cos": "day-of-year phase over 365 or 366 days",
            },
        },
        "evaluation": {
            "strategy": split.strategy,
            "split_algorithm": {
                "spatial": "GroupShuffleSplit grouped by normalized coordinate pair",
                "spatial_block": "GroupShuffleSplit grouped by fixed-origin grid cell",
                "chronological": "latest distinct dates held out",
            }[split.strategy],
            "train_rows": len(split.train_indices),
            "test_rows": len(split.test_indices),
            "train_row_indices": list(split.train_indices),
            "test_row_indices": list(split.test_indices),
            "test_size_requested": test_size,
            "random_state": random_state,
            "spatial_block_size_degrees": (
                block_size_degrees if split.strategy == "spatial_block" else None
            ),
            "shared_split_for_all_candidates": True,
            "preprocessing_fit_scope": "training_rows_only",
        },
        "models": [
            {
                "name": "historical_climatology",
                "features": list(BASELINE_FEATURE_COLUMNS),
                "location_month_statistic": "training median",
                "fallbacks": ["training month median", "training global median"],
            },
            {
                "name": "linear_regression",
                "features": list(MODEL_FEATURE_COLUMNS),
                "preprocessing": "training-fold median imputation and standard scaling",
            },
            {
                "name": "random_forest",
                "features": list(MODEL_FEATURE_COLUMNS),
                "hyperparameters": {
                    "n_estimators": 300,
                    "min_samples_leaf": 2,
                    "random_state": random_state,
                    "n_jobs": -1,
                },
                "preprocessing": "training-fold median imputation",
            },
        ],
        "runtime": {
            "python": platform.python_version(),
            "numpy": np.__version__,
            "pandas": pd.__version__,
            "scikit_learn": sklearn.__version__,
        },
        "outputs": [
            "predictions.csv",
            "metrics.json",
            "metadata.json",
        ],
        "model_artifacts_saved": False,
        "physical_calibration_performed": False,
        "metric_interpretation": (
            "Exploratory numeric-label comparison only; do not describe as "
            "Celsius accuracy, validated LST performance, or physical calibration."
        ),
    }


def _resolve_output_directory(
    output_directory: Path | None,
    *,
    split_strategy: str,
) -> Path:
    if output_directory is not None:
        return output_directory.resolve()
    timestamp = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%S%fZ")
    return DEFAULT_OUTPUT_ROOT / f"{split_strategy}-{timestamp}"


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--dataset", type=Path, default=DEFAULT_DATASET)
    parser.add_argument(
        "--split",
        choices=SPLIT_STRATEGIES,
        default="chronological",
    )
    parser.add_argument("--output-dir", type=Path)
    parser.add_argument("--test-size", type=float, default=0.2)
    parser.add_argument("--random-state", type=int, default=42)
    parser.add_argument("--block-size-degrees", type=float, default=0.02)
    args = parser.parse_args()
    result = run_experiment(
        args.dataset,
        split_strategy=args.split,
        output_directory=args.output_dir,
        test_size=args.test_size,
        random_state=args.random_state,
        block_size_degrees=args.block_size_degrees,
    )
    print(f"Status: {EXPERIMENT_STATUS}")
    print(f"Split: {result.split_strategy}")
    print(f"Dataset SHA-256: {result.dataset_sha256}")
    print(f"Train/test rows: {result.train_rows}/{result.test_rows}")
    print(f"Output directory: {result.output_directory}")


if __name__ == "__main__":
    main()
