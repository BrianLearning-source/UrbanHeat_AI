"""Prediction endpoint calling the authoritative inference helper."""

import math
from typing import Any

import pandas as pd
from fastapi import APIRouter, Depends, HTTPException

from ..calibration import SurfaceMetadata, calibrate_model1_prediction
from ..config import settings
from ..dependencies import get_model_bundles, get_repository
from ..models_loader import (
    explain_model1,
    explain_weekly,
    predict_layer,
    weekly_feature_frame,
)
from ..repositories.supabase import MODEL1_TABLE, MODEL2_TABLE, RepositoryError
from ..schemas import (
    CalibrationMetadata,
    DatasetVersionMetadata,
    EvaluationMetadata,
    ModelOutput,
    PredictionQuality,
    PredictRequest,
    PredictResponse,
)
from ..quality import EVALUATION_END, EVALUATION_START, evaluation_status

router = APIRouter(tags=["predict"])

TABLES = {"model1": MODEL1_TABLE, "model2": MODEL2_TABLE}
OUTPUT_COLUMNS = {"model1": "predicted_lst_c", "model2": "predicted_anomaly_c"}


def _finite(value: object) -> float | None:
    if value is None or pd.isna(value):
        return None
    try:
        number = float(value)
    except (TypeError, ValueError):
        return None
    return number if math.isfinite(number) else None


def _feature_values(row: pd.Series, features: list[str]) -> dict[str, object]:
    values: dict[str, object] = {}
    for feature in features:
        number = _finite(row.get(feature))
        values[feature] = number if number is not None else None
    return values


@router.post("/predict", response_model=PredictResponse)
def predict(
    request: PredictRequest,
    repository=Depends(get_repository),
    bundles=Depends(get_model_bundles),
) -> PredictResponse:
    point_id = request.point_id
    week = request.week_start.isoformat()
    fallback = settings.aqua_share_fallback
    try:
        version = repository.active_dataset_version()
    except Exception as exc:
        raise HTTPException(status_code=503, detail=str(exc)) from exc
    warnings: list[str] = [
        "Weekly prediction uses the latest archived NDVI/NDBI features and "
        "calendar inputs; no weather forecast inputs are used."
    ]
    if fallback is not None:
        warnings.append(
            "An operator-configured aqua_share fallback "
            f"({fallback}) is enabled and will be reported when applied."
        )

    point_row = repository.fetch_point(point_id) or {}
    latitude = _finite(point_row.get("latitude"))
    longitude = _finite(point_row.get("longitude"))
    if not point_row:
        warnings.append(f"No grid point record was found for point_id {point_id}.")

    outputs: dict[str, ModelOutput] = {}
    quality_status = "complete"
    quality_is_full_week: bool | None = None
    quality_label_valid: bool | None = None
    quality_n_real_days: int | None = None
    for name in ("model1", "model2"):
        bundle = bundles[name]
        features = list(bundle["features"])
        if name == "model1":
            rows = repository.fetch_model1_rows(week, features, point_id)
        else:
            rows = repository.fetch_model2_rows(week, features, point_id)

        notes: list[str] = []
        if rows.empty:
            if name == "model2":
                quality_status = "no_source"
            outputs[name] = ModelOutput(
                status="no_source_row",
                model_version=bundle.get("model_version"),
                target=bundle.get("target"),
                unit="degree_Celsius",
                source_table=TABLES[name],
                features=features,
                notes=["No source row for this point and week."],
            )
            warnings.append(f"{name}: no source row for point {point_id}, week {week}.")
            continue

        row = rows.iloc[0]
        if name == "model2":
            quality_is_full_week = (
                bool(row.get("is_full_week"))
                if row.get("is_full_week") is not None
                else None
            )
            quality_label_valid = (
                bool(row.get("label_valid"))
                if row.get("label_valid") is not None
                else None
            )
            quality_n_real_days = (
                int(row.get("n_real_days"))
                if row.get("n_real_days") is not None
                else None
            )
            if quality_is_full_week is False:
                quality_status = "incomplete"
            elif quality_label_valid is False:
                quality_status = "invalid_label"
        frame = pd.DataFrame([{column: row.get(column) for column in features}])
        frame.insert(0, "week_start", week)
        frame.insert(0, "point_id", point_id)
        for feature in features:
            frame[feature] = pd.to_numeric(frame[feature], errors="coerce")

        applied_fallback = False
        if name == "model1" and fallback is not None:
            missing_aqua = frame["aqua_share"].isna()
            if missing_aqua.any():
                frame.loc[missing_aqua, "aqua_share"] = fallback
                applied_fallback = True
                notes.append(
                    f"aqua_share fallback {fallback} applied to "
                    f"{int(missing_aqua.sum())} missing value(s)."
                )

        missing = [
            feature for feature in features if frame[feature].isna().any()
        ]
        if missing:
            if name == "model2":
                quality_status = "missing_features"
            outputs[name] = ModelOutput(
                status="missing_features",
                model_version=bundle.get("model_version"),
                target=bundle.get("target"),
                unit="degree_Celsius",
                source_table=TABLES[name],
                features=features,
                feature_values=_feature_values(frame.iloc[0], features),
                notes=[f"Missing required features: {', '.join(missing)}.", *notes],
            )
            warnings.append(
                f"{name}: missing features for point {point_id}, week {week}: "
                f"{', '.join(missing)}."
            )
            continue

        try:
            predictions, helper_notes = predict_layer(
                frame, bundles, name, aqua_share_fallback=fallback
            )
            value = _finite(predictions.iloc[0])
            notes.extend(helper_notes)
            if applied_fallback:
                notes.append("Output used an explicitly configured aqua_share fallback.")
        except Exception as exc:
            if name == "model2":
                quality_status = "inference_error"
            outputs[name] = ModelOutput(
                status="inference_error",
                model_version=bundle.get("model_version"),
                target=bundle.get("target"),
                unit="degree_Celsius",
                source_table=TABLES[name],
                features=features,
                feature_values=_feature_values(frame.iloc[0], features),
                notes=[f"{type(exc).__name__}: {exc}", *notes],
            )
            warnings.append(f"{name}: inference failed: {type(exc).__name__}: {exc}")
            continue

        calibration_meta: CalibrationMetadata | None = None
        if name == "model1" and value is not None:
            surface = SurfaceMetadata(
                point_id=point_id,
                latitude=latitude,
                longitude=longitude,
                ndvi=_finite(row.get("ndvi")),
                ndbi=_finite(row.get("ndbi")),
                landcover_class=(
                    str(point_row["landcover_class"])
                    if point_row.get("landcover_class") is not None
                    else None
                ),
                builtup_pct=_finite(point_row.get("builtup_pct")),
                observation_date=request.week_start,
            )
            calibration_result = calibrate_model1_prediction(value, surface)
            value = calibration_result.calibrated_lst_c
            calibration_meta = CalibrationMetadata(
                status=calibration_result.status,
                applied=calibration_result.applied,
                raw_value_c=calibration_result.raw_model1_lst_c,
                calibrated_value_c=calibration_result.calibrated_lst_c,
                surface_category=calibration_result.surface_category,
                calibration_version=calibration_result.calibration_version,
                provenance=calibration_result.provenance,
                explanation=calibration_result.explanation,
                reference_sample_count=calibration_result.reference_sample_count,
                min_required_samples=calibration_result.min_required_samples,
            )
            notes.append(calibration_result.explanation)

        shap_factors: list[dict[str, object]] = []
        shap_base: float | None = None
        shap_notes: list[str] = []
        if name == "model1":
            shap_factors, shap_base, shap_notes = explain_model1(frame, bundles)

        outputs[name] = ModelOutput(
            status="available",
            model_version=bundle.get("model_version"),
            target=bundle.get("target"),
            unit="degree_Celsius",
            value_c=value,
            source_table=TABLES[name],
            features=features,
            feature_values=_feature_values(frame.iloc[0], features),
            shap_factors=shap_factors,
            shap_base_value_c=shap_base,
            shap_notes=shap_notes,
            notes=notes,
            calibration=calibration_meta,
        )

    if outputs["model1"].status == "available" and outputs["model2"].status == "available":
        warnings.append(
            "Model 1 LST and Model 2 anomaly are separate layers; they are not "
            "averaged or added together."
        )

    # Archive Model 1 is the primary source, matching /heatmap. Weekly rows are
    # only a fallback when the archive has no Model 1 row for this point/week.
    if outputs["model1"].status == "no_source_row":
        try:
            weekly_rows = repository.fetch_weekly_lst_points(week, point_id)
        except (RepositoryError, AttributeError):
            weekly_rows = []
        weekly_row = weekly_rows[0] if weekly_rows else None
        if weekly_row is not None:
            stored_value = _finite(weekly_row.get("predicted_lst_c"))
            frame, feature_notes = weekly_feature_frame(weekly_row, week)
            value = None
            if frame is not None:
                try:
                    model_frame = frame.copy()
                    model_frame.insert(0, "week_start", week)
                    model_frame.insert(0, "point_id", point_id)
                    predicted, _ = predict_layer(
                        model_frame,
                        bundles,
                        "model1",
                        aqua_share_fallback=fallback,
                    )
                    value = _finite(predicted.iloc[0])
                except Exception:
                    value = None
            if value is None:
                value = stored_value
            if value is not None:
                weekly_version = str(
                    bundles["model1"].get("model_version")
                    or "urbanheat_extratrees_lst_v1_fixed"
                )
                features = (
                    list(bundles["model1"].get("features", []))
                    if frame is not None
                    else []
                )
                feature_values = (
                    {
                        column: _finite(frame.iloc[0].get(column))
                        for column in frame.columns
                    }
                    if frame is not None
                    else {}
                )
                shap_factors, shap_base, shap_notes = explain_weekly(
                    weekly_row, week, bundles
                )
                if latitude is None:
                    latitude = _finite(weekly_row.get("latitude"))
                if longitude is None:
                    longitude = _finite(weekly_row.get("longitude"))
                notes = [
                    "Weekly prediction computed by Model 1 v1 from stored "
                    "ndvi/ndbi features."
                    if frame is not None
                    else "Weekly row has no ndvi/ndbi; using stored predicted_lst_c."
                ]
                notes.extend(feature_notes)
                outputs["model1"] = ModelOutput(
                    status="available",
                    model_version=weekly_version,
                    target="weekly_lst_prediction_point.predicted_lst_c",
                    unit="degree_Celsius",
                    value_c=value,
                    source_table="weekly_lst_prediction_point",
                    features=features,
                    feature_values=feature_values,
                    shap_factors=shap_factors,
                    shap_base_value_c=shap_base,
                    shap_notes=shap_notes,
                    notes=notes,
                )
                outputs["model2"] = ModelOutput(
                    status="not_available",
                    model_version=None,
                    target="spatial_anomaly_c",
                    unit="degree_Celsius",
                    source_table="weekly_lst_prediction_point",
                    features=[],
                    notes=[
                        "Model 2 anomaly is not available for weekly point predictions."
                    ],
                )
                warnings.append(
                    "This point/week uses weekly_lst_prediction_point "
                    f"(Model 1 {weekly_version}); Model 2 anomaly is not available."
                )

    return PredictResponse(
        point_id=point_id,
        week_start=request.week_start,
        latitude=latitude,
        longitude=longitude,
        model1=outputs["model1"],
        model2=outputs["model2"],
        warnings=warnings,
        prediction_persisted=False,
        dataset_version=DatasetVersionMetadata(
            id=str(version["id"]),
            version_code=str(version["version_code"]),
            status=str(version["status"]),
            grid_count=int(version["grid_count"]),
        ),
        quality=PredictionQuality(
            week=request.week_start,
            is_full_week=quality_is_full_week,
            label_valid=quality_label_valid,
            n_real_days=quality_n_real_days,
            evaluation=EvaluationMetadata(
                status=evaluation_status(request.week_start),
                period_start=EVALUATION_START,
                period_end=EVALUATION_END,
            ),
            status=quality_status,
        ),
    )
