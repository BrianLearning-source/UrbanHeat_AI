"""Cached loading of the two authoritative fixed model bundles."""

from functools import lru_cache
import importlib.util
from pathlib import Path

import pandas as pd

from .config import settings

MODEL1_FILE = "urbanheat_extratrees_lst_v1_fixed.joblib"
MODEL2_FILE = "urbanheat_spatial_anomaly_hgb_v1_fixed.joblib"


@lru_cache(maxsize=1)
def inference_module():
    path = (settings.model_dir.parent / "inference.py").resolve()
    if not path.is_file():
        raise FileNotFoundError(f"Authoritative inference.py not found: {path}")
    spec = importlib.util.spec_from_file_location("urbanheat_fixed_inference", path)
    if spec is None or spec.loader is None:
        raise ImportError(f"Cannot load authoritative inference.py: {path}")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


@lru_cache(maxsize=1)
def get_bundles() -> dict[str, dict]:
    module = inference_module()
    for filename in (MODEL1_FILE, MODEL2_FILE):
        if not (settings.model_dir / filename).is_file():
            raise FileNotFoundError(f"Model bundle not found: {filename}")

    model1, model2 = module.load_models(settings.model_dir)
    for name, bundle in (("model1", model1), ("model2", model2)):
        if not isinstance(bundle, dict):
            raise TypeError(f"{name} bundle is not a dictionary")
        if not bundle.get("features") or not hasattr(bundle.get("model"), "predict"):
            raise ValueError(f"{name} bundle lacks features or a predict-capable model")
    return {"model1": model1, "model2": model2}


def validate_bundles() -> dict[str, object]:
    """Sanity-check both models through the official inference helper.

    Placeholder inputs are used only for this load/predict check and are never
    returned as application predictions.
    """
    module = inference_module()
    bundles = get_bundles()
    features: dict[str, object] = {
        "point_id": 1,
        "week_start": "2026-05-04",
    }
    for bundle in bundles.values():
        for name in bundle["features"]:
            features.setdefault(name, 0.0)
    frame = pd.DataFrame([features])
    result = module.predict_layers(
        frame,
        model1_bundle=bundles["model1"],
        model2_bundle=bundles["model2"],
    )
    lst = float(result.iloc[0]["predicted_lst_c"])
    anomaly = float(result.iloc[0]["predicted_anomaly_c"])
    if not (pd.notna(lst) and pd.notna(anomaly)):
        raise ValueError("Model sanity prediction returned a missing value")
    return {
        "model1_features": list(bundles["model1"]["features"]),
        "model2_features": list(bundles["model2"]["features"]),
        "sanity_predicted_lst_c": lst,
        "sanity_predicted_anomaly_c": anomaly,
    }


def predict_available(
    frame: pd.DataFrame,
    bundles: dict[str, dict],
    available: dict[str, bool],
    aqua_share_fallback: float | None = None,
) -> tuple[pd.DataFrame, list[str]]:
    """Run the official predict_layers helper for the available layers only.

    When a layer is unavailable, its required columns are filled with inert
    placeholders so the official helper can still run for the other layer.
    Placeholder-derived outputs are discarded and never returned.
    """
    module = inference_module()
    notes: list[str] = []
    working = frame.copy()
    if not all(available.values()):
        for name, bundle in bundles.items():
            if available.get(name):
                continue
            for feature in bundle["features"]:
                if feature not in working.columns:
                    working[feature] = 0.0
                else:
                    working[feature] = working[feature].fillna(0.0)
            notes.append(
                f"{name}: layers skipped; inert placeholders used only for the "
                "official helper call and its output discarded"
            )
        if not available.get("model1", False) and (
            "aqua_share" not in working.columns
            or working["aqua_share"].isna().any()
        ):
            working["aqua_share"] = 0.0

    predicted = module.predict_layers(
        working,
        model1_bundle=bundles["model1"],
        model2_bundle=bundles["model2"],
        aqua_share_fallback=aqua_share_fallback,
    )
    result = predicted[["point_id", "week_start"]].copy()
    result["predicted_lst_c"] = (
        predicted["predicted_lst_c"] if available.get("model1", False) else pd.NA
    )
    result["predicted_anomaly_c"] = (
        predicted["predicted_anomaly_c"] if available.get("model2", False) else pd.NA
    )
    return result, notes


def predict_layer(
    frame: pd.DataFrame,
    bundles: dict[str, dict],
    layer: str,
    aqua_share_fallback: float | None = None,
) -> tuple[pd.Series, list[str]]:
    """Predict one authoritative layer using only that layer's source features."""
    if layer not in ("model1", "model2"):
        raise ValueError(f"Unknown layer: {layer}")
    other = "model2" if layer == "model1" else "model1"
    result, notes = predict_available(
        frame,
        bundles,
        {layer: True, other: False},
        aqua_share_fallback=aqua_share_fallback,
    )
    column = "predicted_lst_c" if layer == "model1" else "predicted_anomaly_c"
    return result[column], notes


def layer_availability(frame: pd.DataFrame, bundles: dict[str, dict]) -> dict[str, bool]:
    availability: dict[str, bool] = {}
    for name, bundle in bundles.items():
        features = list(bundle["features"])
        missing_columns = [feature for feature in features if feature not in frame.columns]
        if missing_columns:
            availability[name] = False
            continue
        availability[name] = bool(
            frame[features].notna().all(axis=1).to_numpy().any()
        )
    return availability


def model_status() -> dict[str, object]:
    try:
        details = validate_bundles()
        return {
            "loaded": True,
            "model1": True,
            "model2": True,
            "details": details,
        }
    except Exception as exc:
        return {
            "loaded": False,
            "model1": False,
            "model2": False,
            "error": f"{type(exc).__name__}: {exc}",
        }


def model_paths() -> dict[str, str]:
    return {
        name: str((settings.model_dir / filename).resolve())
        for name, filename in (("model1", MODEL1_FILE), ("model2", MODEL2_FILE))
    }


def clean_model_dir() -> Path:
    return settings.model_dir.resolve()


FEATURE_TITLES = {
    "ndvi": "Low Canopy Deficit (NDVI)",
    "ndbi": "Built-up Surface (NDBI)",
    "aqua_share": "Aqua Satellite Share",
    "doy_sin": "Seasonality (sin DOY)",
    "doy_cos": "Seasonality (cos DOY)",
    "latitude": "Latitude",
    "longitude": "Longitude",
}

_EXPLAINERS: dict[int, object] = {}


def _explainer_for(bundle: dict):
    import shap

    model = bundle["model"]
    key = id(model)
    explainer = _EXPLAINERS.get(key)
    if explainer is None:
        explainer = shap.TreeExplainer(model)
        _EXPLAINERS[key] = explainer
    return explainer


def _number(value: object) -> float | None:
    try:
        number = float(value)
    except (TypeError, ValueError):
        return None
    return number if number == number and abs(number) != float("inf") else None


def _explain_bundle(
    bundle: dict, frame: pd.DataFrame, label: str = "Model 1"
) -> tuple[list[dict[str, object]], float | None, list[str]]:
    import numpy as np

    features = list(bundle["features"])
    if frame.empty or any(feature not in frame.columns for feature in features):
        return [], None, [f"SHAP unavailable: required {label} features are missing."]
    X = frame[features].apply(pd.to_numeric, errors="coerce")
    if X.isna().any().any():
        return [], None, [f"SHAP unavailable: {label} features contain missing values."]
    try:
        explainer = _explainer_for(bundle)
        values = np.asarray(explainer.shap_values(X.iloc[[0]]), dtype=float)
        if values.ndim == 3:
            values = values[0]
        if values.ndim == 2:
            row = values[0] if values.shape[0] == 1 else values[:, 0]
        else:
            row = values.reshape(-1)
        if row.shape[0] != len(features):
            return [], None, ["SHAP unavailable: unexpected attribution shape."]
        expected = np.ravel(explainer.expected_value)
        base_raw = float(expected[0]) if expected.size else 0.0
    except Exception as exc:
        return [], None, [f"SHAP unavailable: {type(exc).__name__}: {exc}"]

    offset = float(bundle.get("offset_c") or 0.0)
    base_c = base_raw - offset
    contributions = [float(value) for value in row]
    total = sum(abs(value) for value in contributions) or 1.0
    percentages = [round(abs(value) / total * 100) for value in contributions]
    diff = 100 - sum(percentages)
    if diff and percentages:
        percentages[percentages.index(max(percentages))] += diff

    factors: list[dict[str, object]] = []
    for index, feature in enumerate(features):
        contribution = contributions[index]
        share = percentages[index]
        increase = contribution >= 0
        sign = "+" if increase else "-"
        factors.append(
            {
                "feature": feature,
                "title": FEATURE_TITLES.get(feature, feature),
                "value": float(X.iloc[0][feature]),
                "contribution_celsius": round(contribution, 4),
                "percentage": int(share),
                "direction": "increase" if increase else "decrease",
                "impact_label": f"{sign}{share}% impact",
            }
        )
    factors.sort(key=lambda item: item["percentage"], reverse=True)
    notes = [
        f"SHAP values explain the {label} prediction; they are attributions, "
        "not causal effects."
    ]
    return factors, round(base_c, 4), notes


def explain_model1(
    frame: pd.DataFrame, bundles: dict[str, dict]
) -> tuple[list[dict[str, object]], float | None, list[str]]:
    """Return SHAP attributions for Model 1 and the offset-adjusted base value."""
    return _explain_bundle(bundles["model1"], frame, "Model 1")


def weekly_feature_frame(
    row: dict[str, object], week: str
) -> tuple[pd.DataFrame | None, list[str]]:
    """Build a 7-feature row for the v1 Model 1 bundle from stored features."""
    import math
    from datetime import date

    latitude = _number(row.get("latitude"))
    longitude = _number(row.get("longitude"))
    ndvi = _number(row.get("ndvi"))
    ndbi = _number(row.get("ndbi"))
    if None in (latitude, longitude, ndvi, ndbi):
        return None, ["ndvi/ndbi features are not stored for this row."]
    try:
        doy = date.fromisoformat(str(week)[:10]).timetuple().tm_yday
    except ValueError:
        return None, ["invalid week_start."]
    aqua = _number(row.get("aqua_share"))
    frame = pd.DataFrame(
        [
            {
                "latitude": latitude,
                "longitude": longitude,
                "ndvi": ndvi,
                "ndbi": ndbi,
                "aqua_share": aqua if aqua is not None else 0.45,
                "doy_sin": math.sin(2 * math.pi * doy / 365.25),
                "doy_cos": math.cos(2 * math.pi * doy / 365.25),
            }
        ]
    )
    return frame, []


def explain_weekly(
    row: dict[str, object], week: str, bundles: dict[str, dict]
) -> tuple[list[dict[str, object]], float | None, list[str]]:
    """Return SHAP attributions for a weekly row using the v1 Model 1 bundle."""
    frame, notes = weekly_feature_frame(row, week)
    if frame is None:
        return [], None, ["SHAP unavailable: " + " ".join(notes)]
    return _explain_bundle(bundles["model1"], frame, "Model 1")
