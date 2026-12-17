from __future__ import annotations

import math
from datetime import date as Date

import pandas as pd
from fastapi import APIRouter, Depends, HTTPException, Query

from ..calibration import SurfaceMetadata, calibrate_model1_prediction
from ..config import settings
from ..dependencies import get_model_bundles, get_repository
from ..mitigation_rules import RuleContext, build_heat_context, build_recommendations
from ..models_loader import predict_layer
from ..quality import EVALUATION_END, EVALUATION_START, evaluation_status
from ..repositories.supabase import MODEL1_TABLE, MODEL2_TABLE
from ..schemas import (
    CalibrationMetadata,
    DatasetVersionMetadata,
    EvaluationMetadata,
    MitigationsResponse,
    PredictionQuality,
)

router = APIRouter(tags=["mitigations"])

TABLES = {"model1": MODEL1_TABLE, "model2": MODEL2_TABLE}


def _parse_week(value: str) -> Date:
    if len(value) != 10:
        raise HTTPException(status_code=422, detail="week must be an exact ISO date (YYYY-MM-DD)")
    try:
        parsed = Date.fromisoformat(value)
    except ValueError as exc:
        raise HTTPException(status_code=422, detail="week must be an exact ISO date (YYYY-MM-DD)") from exc
    if parsed.weekday() != 0:
        raise HTTPException(status_code=422, detail="week must be a Monday (Monday-based week)")
    return parsed


def _finite(value: object) -> float | None:
    if value is None or (isinstance(value, float) and math.isnan(value)):
        return None
    try:
        if pd.isna(value):
            return None
    except Exception:
        pass
    try:
        number = float(value)
    except (TypeError, ValueError):
        return None
    return number if math.isfinite(number) else None


def _feature_values(row: pd.Series, features: list[str]) -> dict[str, float | None]:
    values: dict[str, float | None] = {}
    for feature in features:
        values[feature] = _finite(row.get(feature))
    return values


@router.get("/mitigations", response_model=MitigationsResponse)
def get_mitigations(
    point_id: int = Query(..., gt=0),
    week: str = Query(..., description="Monday date, YYYY-MM-DD"),
    repository=Depends(get_repository),
    bundles=Depends(get_model_bundles),
) -> MitigationsResponse:
    target_week = _parse_week(week)
    week_value = target_week.isoformat()
    fallback = settings.aqua_share_fallback

    try:
        version = repository.active_dataset_version()
        point_row = repository.fetch_point(point_id) or {}
    except Exception as exc:
        raise HTTPException(status_code=503, detail=str(exc)) from exc

    latitude = _finite(point_row.get("latitude"))
    longitude = _finite(point_row.get("longitude"))
    warnings: list[str] = [
        "Recommendations are rule-based planning options derived from available model outputs and input features. They are not measured cooling impacts."
    ]
    if not point_row:
        warnings.append(f"No grid point record was found for point_id {point_id}.")
    if fallback is not None:
        warnings.append(f"An operator-configured aqua_share fallback ({fallback}) is enabled and will be reported when applied.")

    model1_value: float | None = None
    model2_value: float | None = None
    model1_status = "no_source_row"
    model2_status = "no_source_row"
    model1_calibration = None
    model1_feature_values: dict[str, float | None] = {}
    feature_values: dict[str, float | None] = {}
    quality_status = "complete"
    quality_is_full_week: bool | None = None
    quality_label_valid: bool | None = None
    quality_n_real_days: int | None = None

    # Model 1 prediction (real)
    model1_bundle = bundles["model1"]
    model1_features = list(model1_bundle["features"])
    model1_rows = repository.fetch_model1_rows(week_value, model1_features, point_id)
    if model1_rows.empty:
        warnings.append(f"model1: no source row for point {point_id}, week {week_value}.")
    else:
        row = model1_rows.iloc[0]
        frame = pd.DataFrame([{column: row.get(column) for column in model1_features}])
        frame.insert(0, "week_start", week_value)
        frame.insert(0, "point_id", point_id)
        for feature in model1_features:
            frame[feature] = pd.to_numeric(frame[feature], errors="coerce")
        if fallback is not None and "aqua_share" in frame.columns:
            missing_aqua = frame["aqua_share"].isna()
            if missing_aqua.any():
                frame.loc[missing_aqua, "aqua_share"] = fallback
                warnings.append(
                    f"model1: aqua_share fallback ({fallback}) applied for point {point_id}, week {week_value}."
                )
        model1_feature_values = _feature_values(frame.iloc[0], model1_features)
        missing = [feature for feature in model1_features if frame[feature].isna().any()]
        if missing:
            model1_status = "missing_features"
            warnings.append(f"model1: missing features for point {point_id}, week {week_value}: {', '.join(missing)}.")
        else:
            try:
                predictions, _notes = predict_layer(frame, bundles, "model1", aqua_share_fallback=fallback)
                raw_model1_value = _finite(predictions.iloc[0])
                if raw_model1_value is not None:
                    surface = SurfaceMetadata(
                        point_id=point_id,
                        latitude=latitude,
                        longitude=longitude,
                        ndvi=_finite(row.get("ndvi")),
                        ndbi=_finite(row.get("ndbi")),
                        landcover_class=(str(point_row["landcover_class"]) if point_row.get("landcover_class") is not None else None),
                        builtup_pct=_finite(point_row.get("builtup_pct")),
                        observation_date=target_week,
                    )
                    cal = calibrate_model1_prediction(raw_model1_value, surface)
                    model1_value = cal.calibrated_lst_c
                    model1_status = "available"
                    model1_calibration = CalibrationMetadata(
                        status=cal.status,
                        applied=cal.applied,
                        raw_value_c=cal.raw_model1_lst_c,
                        calibrated_value_c=cal.calibrated_lst_c,
                        surface_category=cal.surface_category,
                        calibration_version=cal.calibration_version,
                        provenance=cal.provenance,
                        explanation=cal.explanation,
                        reference_sample_count=cal.reference_sample_count,
                        min_required_samples=cal.min_required_samples,
                    )
                else:
                    model1_status = "inference_error"
                    model1_calibration = None
            except Exception as exc:
                model1_status = "inference_error"
                model1_calibration = None
                warnings.append(f"model1: inference failed: {type(exc).__name__}: {exc}")

    # Model 2 prediction + features (real)
    model2_bundle = bundles["model2"]
    model2_features = list(model2_bundle["features"])
    model2_rows = repository.fetch_model2_rows(week_value, model2_features, point_id)
    if model2_rows.empty:
        quality_status = "no_source"
        warnings.append(f"model2: no source row for point {point_id}, week {week_value}.")
    else:
        row = model2_rows.iloc[0]
        quality_is_full_week = bool(row.get("is_full_week")) if row.get("is_full_week") is not None else None
        quality_label_valid = bool(row.get("label_valid")) if row.get("label_valid") is not None else None
        quality_n_real_days = int(row.get("n_real_days")) if row.get("n_real_days") is not None else None
        if quality_is_full_week is False:
            quality_status = "incomplete"
        elif quality_label_valid is False:
            quality_status = "invalid_label"

        frame = pd.DataFrame([{column: row.get(column) for column in model2_features}])
        frame.insert(0, "week_start", week_value)
        frame.insert(0, "point_id", point_id)
        for feature in model2_features:
            frame[feature] = pd.to_numeric(frame[feature], errors="coerce")
        feature_values = _feature_values(frame.iloc[0], model2_features)
        missing = [feature for feature in model2_features if frame[feature].isna().any()]
        if missing:
            model2_status = "missing_features"
            quality_status = "missing_features"
            warnings.append(f"model2: missing features for point {point_id}, week {week_value}: {', '.join(missing)}.")
        else:
            try:
                predictions, _notes = predict_layer(frame, bundles, "model2", aqua_share_fallback=fallback)
                model2_value = _finite(predictions.iloc[0])
                model2_status = "available" if model2_value is not None else "inference_error"
                if model2_status == "inference_error":
                    quality_status = "inference_error"
            except Exception as exc:
                model2_status = "inference_error"
                quality_status = "inference_error"
                warnings.append(f"model2: inference failed: {type(exc).__name__}: {exc}")

    for key, value in model1_feature_values.items():
        if feature_values.get(key) is None and value is not None:
            feature_values[key] = value

    rule_context = RuleContext(
        point_id=point_id,
        week_start=week_value,
        latitude=latitude,
        longitude=longitude,
        model1_lst_c=model1_value,
        model1_status=model1_status,
        model2_anomaly_c=model2_value,
        model2_status=model2_status,
        features=feature_values,
    )
    heat_context = build_heat_context(rule_context)
    recommendations, missing_inputs, notes = build_recommendations(rule_context)

    if model1_status == "available" and model2_status == "available":
        warnings.append("Model 1 LST and Model 2 anomaly are separate layers; they are not averaged or added together.")

    return MitigationsResponse(
        point_id=point_id,
        week_start=target_week,
        latitude=latitude,
        longitude=longitude,
        model1_status=model1_status,
        model2_status=model2_status,
        model1_predicted_lst_c=model1_value,
        model2_predicted_anomaly_c=model2_value,
        model1_calibration=model1_calibration,
        heat_context=heat_context,
        recommendations=recommendations,
        missing_inputs=missing_inputs,
        notes=notes,
        warnings=warnings,
        dataset_version=DatasetVersionMetadata(
            id=str(version["id"]),
            version_code=str(version["version_code"]),
            status=str(version["status"]),
            grid_count=int(version["grid_count"]),
        ),
        quality=PredictionQuality(
            week=target_week,
            is_full_week=quality_is_full_week,
            label_valid=quality_label_valid,
            n_real_days=quality_n_real_days,
            evaluation=EvaluationMetadata(
                status=evaluation_status(target_week),
                period_start=EVALUATION_START,
                period_end=EVALUATION_END,
            ),
            status=quality_status,
        ),
    )
