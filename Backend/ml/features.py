"""Feature construction for the first UrbanHeat AI experiment."""

from __future__ import annotations

import math

import numpy as np
import pandas as pd

from .date_utils import parse_observation_date


MODEL_FEATURE_COLUMNS = (
    "latitude",
    "longitude",
    "month_sin",
    "month_cos",
    "day_of_year_sin",
    "day_of_year_cos",
)
BASELINE_FEATURE_COLUMNS = ("latitude", "longitude", "month")


def build_feature_frame(
    observations: pd.DataFrame,
    *,
    date_column: str = "observation_date",
    latitude_column: str = "latitude",
    longitude_column: str = "longitude",
) -> pd.DataFrame:
    """Build inference-available location and cyclical calendar features."""
    required = (date_column, latitude_column, longitude_column)
    missing = [column for column in required if column not in observations]
    if missing:
        raise ValueError(f"Missing required feature source columns: {missing}")

    parsed_dates = [parse_observation_date(value) for value in observations[date_column]]
    if any(value is None for value in parsed_dates):
        raise ValueError(f"{date_column!r} contains missing or invalid dates.")
    dates = pd.Series(
        pd.to_datetime(parsed_dates),
        index=observations.index,
    )

    latitude = pd.to_numeric(observations[latitude_column], errors="coerce")
    longitude = pd.to_numeric(observations[longitude_column], errors="coerce")
    if (
        latitude.isna().any()
        or longitude.isna().any()
        or not np.isfinite(latitude.to_numpy()).all()
        or not np.isfinite(longitude.to_numpy()).all()
        or not latitude.between(-90.0, 90.0).all()
        or not longitude.between(-180.0, 180.0).all()
    ):
        raise ValueError("Latitude and longitude must be finite and in valid ranges.")

    day_of_year = dates.dt.dayofyear.astype(float)
    year_length = dates.dt.is_leap_year.map({True: 366.0, False: 365.0})
    day_angle = 2.0 * 3.141592653589793 * (day_of_year - 1.0) / year_length
    month = dates.dt.month.astype(float)
    month_angle = 2.0 * 3.141592653589793 * (month - 1.0) / 12.0

    return pd.DataFrame(
        {
            "latitude": latitude.astype(float),
            "longitude": longitude.astype(float),
            "month": month,
            "month_sin": month_angle.map(math.sin),
            "month_cos": month_angle.map(math.cos),
            "day_of_year_sin": day_angle.map(math.sin),
            "day_of_year_cos": day_angle.map(math.cos),
        },
        index=observations.index,
    )
