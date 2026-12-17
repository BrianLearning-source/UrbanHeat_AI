"""Prediction endpoint calling the authoritative inference helper."""

import math
from typing import Any

import pandas as pd
from fastapi import APIRouter, Depends

from ..config import settings
from ..dependencies import get_model_bundles, get_repository
from ..models_loader import (
    explain_model1,
    explain_weekly,
    predict_layer,
    weekly_feature_frame,
)
from ..repositories.supabase import MODEL1_TABLE, MODEL2_TABLE, RepositoryError
from ..schemas import ModelOutput, PredictRequest, PredictResponse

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
    warnings: list[str] = [
        "Feature rows are archived weekly values for the target week; this is a "
        "hindcast-style reconstruction, not a forecast without weather inputs."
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
    for name in ("model1", "model2"):
        bundle = bundles[name]
        features = list(bundle["features"])
        if name == "model1":
            rows = repository.fetch_model1_rows(week, features, point_id)
        else:
            rows = repository.fetch_model2_rows(week, features, point_id)

        notes: list[str] = []
        if rows.empty:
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
        )

    if outputs["model1"].status == "available" and outputs["model2"].status == "available":
        warnings.append(
            "Model 1 LST and Model 2 anomaly are separate layers; they are not "
            "averaged or added together."
        )

    if outputs["model1"].status != "available":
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
                version = str(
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
                    model_version=version,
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
                    f"(Model 1 {version}); Model 2 anomaly is not available."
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
    )
