"""Regression metrics shared by candidate experiments."""

from __future__ import annotations

from typing import Sequence

import numpy as np
from sklearn.metrics import mean_absolute_error, mean_squared_error, r2_score


def evaluate_regression(
    observed: Sequence[float] | np.ndarray,
    predicted: Sequence[float] | np.ndarray,
) -> dict[str, float]:
    """Return MAE, RMSE, R2, and signed prediction bias."""
    actual = np.asarray(observed, dtype=float)
    estimate = np.asarray(predicted, dtype=float)
    if actual.ndim != 1 or estimate.ndim != 1 or actual.shape != estimate.shape:
        raise ValueError("Observed and predicted values must be equal-length vectors.")
    if len(actual) < 2:
        raise ValueError("At least two observations are required to calculate R2.")
    if not np.isfinite(actual).all() or not np.isfinite(estimate).all():
        raise ValueError("Observed and predicted values must be finite.")

    errors = estimate - actual
    return {
        "mae": float(mean_absolute_error(actual, estimate)),
        "rmse": float(np.sqrt(mean_squared_error(actual, estimate))),
        "r2": float(r2_score(actual, estimate)),
        "prediction_bias": float(np.mean(errors)),
    }
