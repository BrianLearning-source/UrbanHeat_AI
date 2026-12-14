"""Leakage-aware holdout split utilities."""

from __future__ import annotations

import math
from dataclasses import dataclass
from typing import Sequence

import numpy as np
import pandas as pd
from sklearn.model_selection import GroupShuffleSplit

from .date_utils import parse_observation_date


@dataclass(frozen=True)
class DataSplit:
    train_indices: tuple[int, ...]
    test_indices: tuple[int, ...]
    strategy: str


def validate_unique_observations(
    observations: pd.DataFrame,
    *,
    key_columns: Sequence[str] = ("point_id", "observation_date"),
) -> None:
    """Reject missing or duplicate observation keys before creating a split."""
    missing_columns = [column for column in key_columns if column not in observations]
    if missing_columns:
        raise ValueError(f"Missing observation key columns: {missing_columns}")
    keys = observations.loc[:, list(key_columns)].copy()
    blank_strings = keys.apply(
        lambda column: column.astype("string").str.strip().eq("")
    )
    if keys.isna().any(axis=None) or blank_strings.any(axis=None):
        raise ValueError("Observation key columns cannot contain missing values.")

    for column in key_columns:
        if "date" in column.lower() or "time" in column.lower():
            parsed = [parse_observation_date(value) for value in keys[column]]
            if any(value is None for value in parsed):
                raise ValueError(f"Observation key {column!r} contains invalid dates.")
            keys[column] = parsed
        else:
            keys[column] = keys[column].astype("string").str.strip()

    duplicates = keys.duplicated(subset=list(key_columns), keep=False)
    if duplicates.any():
        examples = (
            keys.loc[duplicates, list(key_columns)]
            .drop_duplicates()
            .head(5)
            .to_dict(orient="records")
        )
        raise ValueError(
            f"Duplicate observation keys for {tuple(key_columns)}; "
            f"examples: {examples}"
        )


def make_spatial_holdout(
    observations: pd.DataFrame,
    *,
    location_columns: Sequence[str] = ("latitude", "longitude"),
    key_columns: Sequence[str] = ("point_id", "observation_date"),
    test_size: float = 0.2,
    random_state: int = 42,
) -> DataSplit:
    """Hold out complete coordinate groups, rejecting duplicate observations."""
    validate_unique_observations(observations, key_columns=key_columns)
    if not 0.0 < test_size < 1.0:
        raise ValueError("test_size must be between zero and one.")

    coordinates = _validated_coordinates(observations, location_columns)
    groups = pd.MultiIndex.from_frame(coordinates).to_flat_index()
    if len(set(groups)) < 2:
        raise ValueError("Spatial holdout requires at least two unique locations.")

    splitter = GroupShuffleSplit(
        n_splits=1,
        test_size=test_size,
        random_state=random_state,
    )
    train, test = next(splitter.split(observations, groups=groups))
    _validate_partition(train, test, len(observations))
    train_groups = set(groups.take(train))
    test_groups = set(groups.take(test))
    if train_groups & test_groups:
        raise RuntimeError("Spatial holdout split contains overlapping locations.")

    return DataSplit(tuple(map(int, train)), tuple(map(int, test)), "spatial")


def spatial_block_ids(
    observations: pd.DataFrame,
    *,
    location_columns: Sequence[str] = ("latitude", "longitude"),
    block_size_degrees: float = 0.02,
) -> tuple[tuple[int, int], ...]:
    """Return fixed-origin geographic grid-cell IDs for each coordinate row."""
    if not math.isfinite(block_size_degrees) or block_size_degrees <= 0.0:
        raise ValueError("block_size_degrees must be a positive finite number.")
    coordinates = _validated_coordinates(observations, location_columns)
    latitude_blocks = np.floor(
        coordinates[location_columns[0]] / block_size_degrees
    )
    longitude_blocks = np.floor(
        coordinates[location_columns[1]] / block_size_degrees
    )
    return tuple(
        (int(latitude_block), int(longitude_block))
        for latitude_block, longitude_block in zip(
            latitude_blocks, longitude_blocks
        )
    )


def make_spatial_block_holdout(
    observations: pd.DataFrame,
    *,
    location_columns: Sequence[str] = ("latitude", "longitude"),
    key_columns: Sequence[str] = ("point_id", "observation_date"),
    test_size: float = 0.2,
    random_state: int = 42,
    block_size_degrees: float = 0.02,
) -> DataSplit:
    """Hold out complete fixed-origin latitude/longitude grid blocks."""
    validate_unique_observations(observations, key_columns=key_columns)
    if not 0.0 < test_size < 1.0:
        raise ValueError("test_size must be between zero and one.")
    blocks = spatial_block_ids(
        observations,
        location_columns=location_columns,
        block_size_degrees=block_size_degrees,
    )
    if len(set(blocks)) < 2:
        raise ValueError("Spatial block holdout requires at least two unique blocks.")
    ordered_blocks = sorted(set(blocks))
    block_indices = {block: index for index, block in enumerate(ordered_blocks)}
    group_ids = np.asarray([block_indices[block] for block in blocks], dtype=int)

    splitter = GroupShuffleSplit(
        n_splits=1,
        test_size=test_size,
        random_state=random_state,
    )
    train, test = next(splitter.split(observations, groups=group_ids))
    _validate_partition(train, test, len(observations))
    if set(blocks[index] for index in train) & set(
        blocks[index] for index in test
    ):
        raise RuntimeError("Spatial block holdout contains overlapping blocks.")
    return DataSplit(
        tuple(map(int, train)),
        tuple(map(int, test)),
        "spatial_block",
    )


def make_chronological_holdout(
    observations: pd.DataFrame,
    *,
    date_column: str = "observation_date",
    key_columns: Sequence[str] = ("point_id", "observation_date"),
    test_size: float = 0.2,
) -> DataSplit:
    """Hold out the latest distinct dates without splitting same-date rows."""
    validate_unique_observations(observations, key_columns=key_columns)
    if date_column not in observations:
        raise ValueError(f"Missing date column: {date_column!r}")
    if not 0.0 < test_size < 1.0:
        raise ValueError("test_size must be between zero and one.")

    parsed_dates = [
        parse_observation_date(value) for value in observations[date_column]
    ]
    if any(value is None for value in parsed_dates):
        raise ValueError(f"{date_column!r} contains missing or invalid dates.")
    normalized_dates = pd.Series(
        pd.to_datetime(parsed_dates),
        index=observations.index,
    )
    unique_dates = sorted(normalized_dates.unique())
    if len(unique_dates) < 2:
        raise ValueError("Chronological holdout requires at least two dates.")

    cutoff_index = int(len(unique_dates) * (1.0 - test_size))
    cutoff_index = min(max(cutoff_index, 1), len(unique_dates) - 1)
    cutoff = unique_dates[cutoff_index]
    train = tuple(
        int(index)
        for index, value in enumerate(normalized_dates)
        if value < cutoff
    )
    test = tuple(
        int(index)
        for index, value in enumerate(normalized_dates)
        if value >= cutoff
    )
    _validate_partition(train, test, len(observations))
    if set(normalized_dates.iloc[list(train)]) & set(normalized_dates.iloc[list(test)]):
        raise RuntimeError("Chronological holdout split contains overlapping dates.")

    return DataSplit(train, test, "chronological")


def _validated_coordinates(
    observations: pd.DataFrame,
    location_columns: Sequence[str],
) -> pd.DataFrame:
    missing_columns = [
        column for column in location_columns if column not in observations
    ]
    if missing_columns:
        raise ValueError(f"Missing spatial grouping columns: {missing_columns}")
    if len(location_columns) != 2:
        raise ValueError("Spatial grouping requires latitude and longitude columns.")
    coordinates = observations.loc[:, list(location_columns)].apply(
        pd.to_numeric,
        errors="coerce",
    )
    values = coordinates.to_numpy(dtype=float)
    if (
        not np.isfinite(values).all()
        or not coordinates.iloc[:, 0].between(-90.0, 90.0).all()
        or not coordinates.iloc[:, 1].between(-180.0, 180.0).all()
    ):
        raise ValueError(
            "Spatial grouping coordinates must be finite and in valid ranges."
        )
    coordinates.columns = list(location_columns)
    return coordinates


def _validate_partition(
    train_indices: Sequence[int],
    test_indices: Sequence[int],
    row_count: int,
) -> None:
    if len(train_indices) == 0 or len(test_indices) == 0:
        raise ValueError("A holdout split must have nonempty train and test sets.")
    if set(train_indices) & set(test_indices):
        raise RuntimeError("Train and test row indices overlap.")
    if set(train_indices) | set(test_indices) != set(range(row_count)):
        raise RuntimeError("Holdout split does not partition all observation rows.")
