"""Heatmap endpoints using real grid coordinates and authoritative model outputs."""

import math
from datetime import date as Date
from typing import Literal

import pandas as pd
from fastapi import APIRouter, Depends, HTTPException, Query

from ..config import settings
from ..dependencies import get_model_bundles, get_repository
from ..models_loader import predict_layer, weekly_feature_frame
from ..repositories.supabase import MODEL1_TABLE, MODEL2_TABLE, RepositoryError
from ..schemas import HeatmapLayerStatus, HeatmapPoint, HeatmapResponse

router = APIRouter(tags=["heatmap"])

TABLES = {"model1": MODEL1_TABLE, "model2": MODEL2_TABLE}
WEEK_COLUMNS = {"model1": "week", "model2": "week_start"}
OUTPUT_COLUMNS = {"model1": "predicted_lst_c", "model2": "predicted_anomaly_c"}
STATUS_KEYS = {"model1": "lst_status", "model2": "anomaly_status"}
VALUE_KEYS = {"model1": "predicted_lst_c", "model2": "predicted_anomaly_c"}


def _requested_models(model: str) -> list[str]:
    return ["model1", "model2"] if model == "both" else [model]


def _parse_week(value: str) -> Date:
    try:
        parsed = Date.fromisoformat(value[:10])
    except ValueError as exc:
        raise HTTPException(
            status_code=422, detail="week must be an ISO date (YYYY-MM-DD)"
        ) from exc
    if parsed.weekday() != 0:
        raise HTTPException(
            status_code=422, detail="week must be a Monday (Monday-based week)"
        )
    return parsed


def _finite(value: object) -> float | None:
    if value is None or pd.isna(value):
        return None
    try:
        number = float(value)
    except (TypeError, ValueError):
        return None
    return number if math.isfinite(number) else None


def _grid_rows(rows: list[dict]) -> list[dict]:
    grid: list[dict] = []
    for row in rows:
        try:
            point_id = int(row["point_id"])
            latitude = float(row["latitude"])
            longitude = float(row["longitude"])
        except (KeyError, TypeError, ValueError):
            continue
        if not (math.isfinite(latitude) and math.isfinite(longitude)):
            continue
        grid.append(
            {"point_id": point_id, "latitude": latitude, "longitude": longitude}
        )
    return grid


def _finite_int(value: object) -> int | None:
    if value is None:
        return None
    try:
        return int(float(value))
    except (TypeError, ValueError, OverflowError):
        return None


def _weekly_heatmap(
    repository,
    target_week: Date,
    requested: list[str],
    bundles: dict[str, dict],
) -> HeatmapResponse | None:
    """Return weekly point rows, computed with Model 1 v1 when features exist."""
    try:
        rows = repository.fetch_weekly_lst_points(target_week.isoformat())
    except (RepositoryError, AttributeError):
        return None
    if not rows:
        return None

    computed: dict[int, float] = {}
    if "model1" in requested:
        frames: list[pd.DataFrame] = []
        point_ids: list[int] = []
        for row in rows:
            point_id = _finite_int(row.get("point_id"))
            if point_id is None:
                continue
            frame, _ = weekly_feature_frame(row, target_week.isoformat())
            if frame is None:
                continue
            frame.insert(0, "week_start", target_week.isoformat())
            frame.insert(0, "point_id", point_id)
            frames.append(frame)
            point_ids.append(point_id)
        if frames:
            try:
                predicted, _ = predict_layer(
                    pd.concat(frames, ignore_index=True),
                    bundles,
                    "model1",
                    aqua_share_fallback=settings.aqua_share_fallback,
                )
                for point_id, value in zip(point_ids, predicted.to_numpy()):
                    number = _finite(value)
                    if number is not None:
                        computed[point_id] = number
            except Exception:
                computed = {}

    bundle_version = str(
        bundles.get("model1", {}).get("model_version")
        or "urbanheat_extratrees_lst_v1_fixed"
    )
    points: list[HeatmapPoint] = []
    for row in rows:
        point_id = _finite_int(row.get("point_id"))
        latitude = _finite(row.get("latitude"))
        longitude = _finite(row.get("longitude"))
        stored = _finite(row.get("predicted_lst_c"))
        value = computed.get(point_id) if point_id is not None else None
        if value is None:
            value = stored
        if (
            point_id is None
            or latitude is None
            or longitude is None
            or value is None
        ):
            continue
        points.append(
            HeatmapPoint(
                point_id=point_id,
                latitude=latitude,
                longitude=longitude,
                predicted_lst_c=value,
                predicted_anomaly_c=None,
                lst_status=(
                    "available" if "model1" in requested else "not_requested"
                ),
                anomaly_status="not_available",
                observed_lst_c=None,
                model_version=(
                    bundle_version
                    if point_id in computed
                    else str(row.get("model_version") or bundle_version)
                ),
            )
        )
    if not points:
        return None
    points.sort(key=lambda item: item.point_id)

    layers: dict[str, HeatmapLayerStatus] = {}
    if "model1" in requested:
        layers["model1"] = HeatmapLayerStatus(
            source_table="weekly_lst_prediction_point",
            week_column="week_start",
            available_points=len(points),
            missing_points=0,
            notes=[
                f"{len(computed)}/{len(points)} points computed with Model 1 "
                "v1 from stored ndvi/ndbi; the rest use stored values."
            ],
        )
    if "model2" in requested:
        layers["model2"] = HeatmapLayerStatus(
            source_table="weekly_lst_prediction_point",
            week_column="week_start",
            available_points=0,
            missing_points=len(points),
            notes=[
                "Model 2 anomaly is not available for weekly point predictions."
            ],
        )
    return HeatmapResponse(
        week=target_week,
        weekday=target_week.strftime("%A"),
        requested_models=requested,
        grid_points=len(points),
        returned_points=len(points),
        points=points,
        layers=layers,
        warnings=[
            "This week uses weekly_lst_prediction_point: Model 1 v1 is "
            "computed from stored ndvi/ndbi when available; Model 2 anomaly "
            "is not available."
        ],
        model_versions=[bundle_version],
    )


@router.get("/heatmap", response_model=HeatmapResponse)
def get_heatmap(
    week: str = Query(..., description="Monday date, YYYY-MM-DD"),
    model: Literal["both", "model1", "model2"] = "both",
    repository=Depends(get_repository),
    bundles=Depends(get_model_bundles),
) -> HeatmapResponse:
    target_week = _parse_week(week)
    week_value = target_week.isoformat()
    requested = _requested_models(model)
    fallback = settings.aqua_share_fallback
    warnings: list[str] = []

    v2_response = _weekly_heatmap(repository, target_week, requested, bundles)
    if v2_response is not None:
        return v2_response

    try:
        grid = _grid_rows(repository.fetch_grid_points())
    except RepositoryError as exc:
        warnings.append(
            f"Grid table coordinates were unavailable ({exc}); using coordinates "
            "from the authoritative model source tables."
        )
        grid = _grid_rows(repository.fetch_grid_points_from_model_tables())
    if not grid:
        warnings.append("No valid grid coordinates were returned by the repository.")
    combined = pd.DataFrame(grid)
    if combined.empty:
        combined = pd.DataFrame(columns=["point_id", "latitude", "longitude"])
    combined["week_start"] = week_value

    source_frames: dict[str, pd.DataFrame] = {}
    for name in requested:
        features = list(bundles[name]["features"])
        if name == "model1":
            frame = repository.fetch_model1_rows(week_value, features)
        else:
            frame = repository.fetch_model2_rows(week_value, features)
        if not frame.empty:
            frame["point_id"] = pd.to_numeric(frame["point_id"], errors="coerce")
            frame = frame.dropna(subset=["point_id"]).drop_duplicates(
                "point_id", keep="first"
            )
            frame["point_id"] = frame["point_id"].astype(int)
            frame["week_start"] = week_value
        source_frames[name] = frame
        if frame.empty:
            warnings.append(
                f"{name}: no source rows for {week_value} in {TABLES[name]}."
            )

        extra = ["lst_weekly_real"] if name == "model1" else []
        for column in [*features, *extra]:
            if column in frame.columns:
                values = frame.set_index("point_id")[column]
                combined[f"{name}_{column}"] = combined["point_id"].map(values)
            else:
                combined[f"{name}_{column}"] = pd.NA
        combined[f"{name}_has_row"] = combined["point_id"].isin(frame["point_id"])

    if fallback is not None:
        warnings.append(
            "An operator-configured aqua_share fallback "
            f"({fallback}) was applied where the source value was missing."
        )

    statuses: dict[int, dict[str, str]] = {
        row.point_id: {"lst_status": "not_requested", "anomaly_status": "not_requested"}
        for row in combined.itertuples()
    }
    values: dict[int, dict[str, float | None]] = {
        row.point_id: {"predicted_lst_c": None, "predicted_anomaly_c": None}
        for row in combined.itertuples()
    }

    for name in requested:
        features = list(bundles[name]["features"])
        frame = pd.DataFrame(
            {"point_id": combined["point_id"], "week_start": combined["week_start"]}
        )
        for feature in features:
            frame[feature] = pd.to_numeric(
                combined[f"{name}_{feature}"], errors="coerce"
            )
        complete = frame[features].notna().all(axis=1)
        expected_key = STATUS_KEYS[name]
        value_key = VALUE_KEYS[name]

        for point_id in combined.loc[~complete, "point_id"]:
            has_row = bool(
                combined.loc[combined["point_id"] == point_id, f"{name}_has_row"].iloc[0]
            )
            statuses[int(point_id)][expected_key] = (
                "missing_features" if has_row else "no_source_row"
            )

        if not complete.any():
            continue
        try:
            predictions, notes = predict_layer(
                frame.loc[complete].copy(),
                bundles,
                name,
                aqua_share_fallback=fallback,
            )
            warnings.extend(notes)
            for point_id, prediction in zip(
                frame.loc[complete, "point_id"].to_numpy(),
                predictions.to_numpy(),
            ):
                statuses[int(point_id)][expected_key] = "available"
                values[int(point_id)][value_key] = _finite(prediction)
        except Exception as exc:
            message = f"{name}: inference unavailable ({type(exc).__name__}: {exc})"
            warnings.append(message)
            for point_id in combined.loc[complete, "point_id"]:
                statuses[int(point_id)][expected_key] = "inference_error"

    points: list[HeatmapPoint] = []
    for row in combined.itertuples():
        point_id = int(row.point_id)
        observed = (
            _finite(getattr(row, "model1_lst_weekly_real", None))
            if "model1" in requested
            else None
        )
        points.append(
            HeatmapPoint(
                point_id=point_id,
                latitude=float(row.latitude),
                longitude=float(row.longitude),
                predicted_lst_c=values[point_id]["predicted_lst_c"],
                predicted_anomaly_c=values[point_id]["predicted_anomaly_c"],
                lst_status=statuses[point_id]["lst_status"],
                anomaly_status=statuses[point_id]["anomaly_status"],
                observed_lst_c=observed,
            )
        )

    layers: dict[str, HeatmapLayerStatus] = {}
    for name in requested:
        available_count = sum(
            1 for item in points if statuses[item.point_id][STATUS_KEYS[name]] == "available"
        )
        layers[name] = HeatmapLayerStatus(
            source_table=TABLES[name],
            week_column=WEEK_COLUMNS[name],
            available_points=available_count,
            missing_points=len(points) - available_count,
            notes=[
                "Model 1 absolute LST (°C)" if name == "model1"
                else "Model 2 spatial anomaly (°C), an independent layer"
            ],
        )

    return HeatmapResponse(
        week=target_week,
        weekday=target_week.strftime("%A"),
        requested_models=requested,
        grid_points=len(points),
        returned_points=len(points),
        points=points,
        layers=layers,
        warnings=warnings,
    )
