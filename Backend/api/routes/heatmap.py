"""Heatmap endpoints using real grid coordinates and authoritative model outputs."""

import math
from datetime import date as Date
from typing import Literal

import pandas as pd
from fastapi import APIRouter, Depends, HTTPException, Query

from ..calibration import (
    DEFAULT_CALIBRATION_REGISTRY,
    SurfaceMetadata,
    calibrate_model1_prediction,
)
from ..config import settings
from ..dependencies import get_model_bundles, get_repository
from ..models_loader import predict_layer, weekly_feature_frame
from ..repositories.supabase import MODEL1_TABLE, MODEL2_TABLE, RepositoryError
from ..schemas import (
    CalibrationMetadata,
    DatasetVersionMetadata,
    EvaluationMetadata,
    HeatmapLayerStatus,
    HeatmapPoint,
    HeatmapResponse,
    PredictionQuality,
)
from ..quality import EVALUATION_END, EVALUATION_START, evaluation_status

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
    version: dict,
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
    evaluation = EvaluationMetadata(
        status=evaluation_status(target_week),
        period_start=EVALUATION_START,
        period_end=EVALUATION_END,
    )
    calibration = CalibrationMetadata(
        status="uncalibrated",
        applied=False,
        surface_category="unknown",
        calibration_version=DEFAULT_CALIBRATION_REGISTRY.calibration_version,
        provenance=DEFAULT_CALIBRATION_REGISTRY.provenance,
        explanation=(
            "Uncalibrated Model 1 satellite-derived LST prediction: no "
            "validated surface calibration parameters exist."
        ),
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
        dataset_version=DatasetVersionMetadata(
            id=str(version["id"]),
            version_code=str(version["version_code"]),
            status=str(version["status"]),
            grid_count=int(version["grid_count"]),
        ),
        evaluation=evaluation,
        quality=PredictionQuality(
            week=target_week,
            evaluation=evaluation,
            status="complete" if "model1" in requested else "no_source",
        ),
        model1_calibration=calibration if "model1" in requested else None,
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

    try:
        version = repository.active_dataset_version()
        grid = _grid_rows(repository.fetch_grid_points())
    except RepositoryError as exc:
        raise HTTPException(status_code=503, detail=str(exc)) from exc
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
            if frame["point_id"].isna().any():
                raise RepositoryError(
                    f"{name}: source rows contain invalid point_id values."
                )
            duplicate_ids = frame.loc[
                frame["point_id"].duplicated(keep=False), "point_id"
            ].unique()
            if len(duplicate_ids):
                raise RepositoryError(
                    f"{name}: duplicate point_id values for {week_value}: "
                    f"{sorted(int(value) for value in duplicate_ids)}."
                )
            frame["point_id"] = frame["point_id"].astype(int)
            frame["week_start"] = week_value
            orphaned = set(frame["point_id"]) - {
                int(row.point_id) for row in combined.itertuples()
            }
            if orphaned:
                raise RepositoryError(
                    f"{name}: orphaned point_id values for active grid "
                    f"{week_value}: {sorted(orphaned)}."
                )
        source_frames[name] = frame
        if frame.empty:
            warnings.append(
                f"{name}: no source rows for {week_value} in {TABLES[name]}."
            )

        extra = (
            ["lst_weekly_real"]
            if name == "model1"
            else ["is_full_week", "label_valid", "n_real_days"]
        )
        for column in [*features, *extra]:
            if column in frame.columns:
                values = frame.set_index("point_id")[column]
                combined[f"{name}_{column}"] = combined["point_id"].map(values)
            else:
                combined[f"{name}_{column}"] = pd.NA
        combined[f"{name}_has_row"] = (
            combined["point_id"].isin(frame["point_id"])
            if "point_id" in frame.columns
            else False
        )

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
    calibration_statuses: dict[int, str | None] = {
        row.point_id: None for row in combined.itertuples()
    }
    surface_categories: dict[int, str | None] = {
        row.point_id: None for row in combined.itertuples()
    }
    model1_calibration_summary: CalibrationMetadata | None = None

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
                pid = int(point_id)
                statuses[pid][expected_key] = "available"
                finite_val = _finite(prediction)
                if name == "model1" and finite_val is not None:
                    point_row = combined.loc[combined["point_id"] == pid].iloc[0]
                    cal_result = calibrate_model1_prediction(
                        finite_val,
                        SurfaceMetadata(
                            point_id=pid,
                            latitude=_finite(point_row.get("latitude")),
                            longitude=_finite(point_row.get("longitude")),
                            ndvi=_finite(point_row.get("model1_ndvi")),
                            ndbi=_finite(point_row.get("model1_ndbi")),
                            observation_date=target_week,
                        ),
                    )
                    values[pid][value_key] = cal_result.calibrated_lst_c
                    calibration_statuses[pid] = cal_result.status
                    surface_categories[pid] = cal_result.surface_category
                    if model1_calibration_summary is None:
                        model1_calibration_summary = CalibrationMetadata(
                            status=cal_result.status,
                            applied=cal_result.applied,
                            surface_category=cal_result.surface_category,
                            calibration_version=cal_result.calibration_version,
                            provenance=cal_result.provenance,
                            explanation=cal_result.explanation,
                            reference_sample_count=cal_result.reference_sample_count,
                            min_required_samples=cal_result.min_required_samples,
                        )
                else:
                    values[pid][value_key] = finite_val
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
        is_full_week = (
            _finite(getattr(row, "model2_is_full_week", None))
            if "model2" in requested
            else None
        )
        label_valid = (
            _finite(getattr(row, "model2_label_valid", None))
            if "model2" in requested
            else None
        )
        n_real_days = (
            _finite(getattr(row, "model2_n_real_days", None))
            if "model2" in requested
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
                lst_calibration_status=calibration_statuses[point_id],
                lst_surface_category=surface_categories[point_id],
                observed_lst_c=observed,
                is_full_week=(
                    bool(is_full_week) if is_full_week is not None else None
                ),
                label_valid=(
                    bool(label_valid) if label_valid is not None else None
                ),
                n_real_days=int(n_real_days) if n_real_days is not None else None,
            )
        )

    layers: dict[str, HeatmapLayerStatus] = {}
    for name in requested:
        available_count = sum(
            1 for item in points if statuses[item.point_id][STATUS_KEYS[name]] == "available"
        )
        layer_points = [
            item for item in points
            if statuses[item.point_id][STATUS_KEYS[name]] == "available"
        ]
        full = sum(
            1 for item in layer_points
            if item.is_full_week is True
        )
        incomplete = sum(
            1 for item in layer_points
            if item.is_full_week is False
        )
        valid = sum(
            1 for item in layer_points
            if item.label_valid is True
        )
        invalid = sum(
            1 for item in layer_points
            if item.label_valid is False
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
            complete_points=full,
            incomplete_points=incomplete,
            valid_label_points=valid,
            invalid_label_points=invalid,
            is_full_week=(
                True
                if full == len(layer_points) and layer_points
                else False
                if incomplete == len(layer_points) and layer_points
                else None
            ),
            label_valid=(
                True
                if valid == len(layer_points) and layer_points
                else False
                if invalid == len(layer_points) and layer_points
                else None
            ),
            n_real_days_min=(
                min(
                    item.n_real_days
                    for item in layer_points
                    if item.n_real_days is not None
                )
                if any(item.n_real_days is not None for item in layer_points)
                else None
            ),
        )

    model2_layer = layers.get("model2")
    quality_status = "not_requested"
    if model2_layer is not None:
        if model2_layer.missing_points:
            quality_status = "partial"
        elif model2_layer.incomplete_points:
            quality_status = "incomplete"
        elif model2_layer.invalid_label_points:
            quality_status = "invalid_label"
        elif model2_layer.available_points:
            quality_status = "complete"
        else:
            quality_status = "no_source"

    if "model1" in requested and model1_calibration_summary is None:
        model1_calibration_summary = CalibrationMetadata(
            status="uncalibrated",
            applied=False,
            surface_category="unknown",
            calibration_version=DEFAULT_CALIBRATION_REGISTRY.calibration_version,
            provenance=DEFAULT_CALIBRATION_REGISTRY.provenance,
            explanation=(
                "Uncalibrated Model 1 satellite-derived LST prediction: no "
                "validated surface calibration parameters exist."
            ),
        )

    # Model 1 archive rows are the primary source, matching /predict. Weekly
    # point rows are only a fallback when the archive has no Model 1 rows.
    if "model1" in requested and source_frames["model1"].empty:
        weekly_response = _weekly_heatmap(
            repository, target_week, requested, bundles, version
        )
        if weekly_response is not None:
            return weekly_response

    return HeatmapResponse(
        week=target_week,
        weekday=target_week.strftime("%A"),
        requested_models=requested,
        grid_points=len(points),
        returned_points=len(points),
        points=points,
        layers=layers,
        warnings=warnings,
        dataset_version=DatasetVersionMetadata(
            id=str(version["id"]),
            version_code=str(version["version_code"]),
            status=str(version["status"]),
            grid_count=int(version["grid_count"]),
        ),
        evaluation=EvaluationMetadata(
            status=evaluation_status(target_week),
            period_start=EVALUATION_START,
            period_end=EVALUATION_END,
        ),
        quality=PredictionQuality(
            week=target_week,
            is_full_week=(
                model2_layer.is_full_week if model2_layer is not None else None
            ),
            label_valid=(
                model2_layer.label_valid if model2_layer is not None else None
            ),
            n_real_days=(
                model2_layer.n_real_days_min
                if model2_layer is not None
                else None
            ),
            evaluation=EvaluationMetadata(
                status=evaluation_status(target_week),
                period_start=EVALUATION_START,
                period_end=EVALUATION_END,
            ),
            status=quality_status,
        ),
        model1_calibration=model1_calibration_summary,
    )
