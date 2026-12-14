"""Reusable, leakage-aware utilities for UrbanHeat AI experiments."""

from .evaluation import evaluate_regression
from .features import (
    BASELINE_FEATURE_COLUMNS,
    MODEL_FEATURE_COLUMNS,
    build_feature_frame,
)
from .models import (
    HistoricalClimatologyRegressor,
    build_estimators,
    build_preprocessor,
)
from .splits import (
    DataSplit,
    make_chronological_holdout,
    make_spatial_holdout,
    validate_unique_observations,
)

__all__ = [
    "BASELINE_FEATURE_COLUMNS",
    "MODEL_FEATURE_COLUMNS",
    "DataSplit",
    "HistoricalClimatologyRegressor",
    "build_estimators",
    "build_feature_frame",
    "build_preprocessor",
    "evaluate_regression",
    "make_chronological_holdout",
    "make_spatial_holdout",
    "validate_unique_observations",
]
