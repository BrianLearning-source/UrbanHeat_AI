"""Preprocessing and estimator definitions; fitting is left to the caller."""

from __future__ import annotations

from typing import Any

import numpy as np
import pandas as pd
from sklearn.base import BaseEstimator, RegressorMixin
from sklearn.ensemble import RandomForestRegressor
from sklearn.impute import SimpleImputer
from sklearn.linear_model import LinearRegression
from sklearn.pipeline import Pipeline
from sklearn.preprocessing import StandardScaler

from .features import BASELINE_FEATURE_COLUMNS


class HistoricalClimatologyRegressor(RegressorMixin, BaseEstimator):
    """Training-only location/month median with month and global fallbacks."""

    def fit(
        self,
        features: pd.DataFrame,
        target: np.ndarray | pd.Series,
    ) -> HistoricalClimatologyRegressor:
        _require_columns(features, BASELINE_FEATURE_COLUMNS)
        values = np.asarray(target, dtype=float)
        if len(features) != len(values) or not len(values):
            raise ValueError("Baseline fit requires equally sized, nonempty inputs.")
        if not np.isfinite(values).all():
            raise ValueError("Baseline training targets must be finite.")

        training = features.loc[:, list(BASELINE_FEATURE_COLUMNS)].copy()
        if training.isna().any(axis=None):
            raise ValueError("Baseline training features cannot contain missing values.")
        training["target"] = values
        self.location_month_medians_ = (
            training.groupby(["latitude", "longitude", "month"])["target"]
            .median()
            .to_dict()
        )
        self.month_medians_ = training.groupby("month")["target"].median().to_dict()
        self.global_median_ = float(training["target"].median())
        self.n_features_in_ = len(BASELINE_FEATURE_COLUMNS)
        self.feature_names_in_ = np.asarray(BASELINE_FEATURE_COLUMNS, dtype=object)
        return self

    def predict_with_fallback(
        self,
        features: pd.DataFrame,
    ) -> tuple[np.ndarray, tuple[str, ...]]:
        if not hasattr(self, "global_median_"):
            raise RuntimeError("Historical baseline must be fit on training data first.")
        _require_columns(features, BASELINE_FEATURE_COLUMNS)
        if features.loc[:, list(BASELINE_FEATURE_COLUMNS)].isna().any(axis=None):
            raise ValueError("Baseline prediction features cannot contain missing values.")

        predictions: list[float] = []
        levels: list[str] = []
        for row in features.loc[:, list(BASELINE_FEATURE_COLUMNS)].itertuples(
            index=False, name=None
        ):
            latitude, longitude, month = row
            location_key = (latitude, longitude, month)
            if location_key in self.location_month_medians_:
                predictions.append(self.location_month_medians_[location_key])
                levels.append("location_month")
            elif month in self.month_medians_:
                predictions.append(self.month_medians_[month])
                levels.append("month")
            else:
                predictions.append(self.global_median_)
                levels.append("global")
        return np.asarray(predictions, dtype=float), tuple(levels)

    def predict(self, features: pd.DataFrame) -> np.ndarray:
        predictions, _ = self.predict_with_fallback(features)
        return predictions


def build_preprocessor(*, scale: bool) -> Pipeline:
    """Return a fresh median imputer and optional scaler for fold-local fitting."""
    steps: list[tuple[str, Any]] = [
        ("imputer", SimpleImputer(strategy="median")),
    ]
    if scale:
        steps.append(("scaler", StandardScaler()))
    return Pipeline(steps)


def build_estimators(*, random_state: int = 42) -> dict[str, Any]:
    """Create unfitted candidate estimators; this function never fits a model."""
    return {
        "historical_climatology": HistoricalClimatologyRegressor(),
        "linear_regression": Pipeline(
            [
                ("preprocessor", build_preprocessor(scale=True)),
                ("estimator", LinearRegression()),
            ]
        ),
        "random_forest": Pipeline(
            [
                ("preprocessor", build_preprocessor(scale=False)),
                (
                    "estimator",
                    RandomForestRegressor(
                        n_estimators=300,
                        min_samples_leaf=2,
                        random_state=random_state,
                        n_jobs=-1,
                    ),
                ),
            ]
        ),
    }


def _require_columns(
    features: pd.DataFrame,
    required: tuple[str, ...],
) -> None:
    missing = [column for column in required if column not in features]
    if missing:
        raise ValueError(f"Missing feature columns: {missing}")
