"""Inference helpers for UrbanHeat AI fixed model package."""
from pathlib import Path
import joblib
import pandas as pd

MODEL_DIR = Path(__file__).parent / "models"

def load_models(model_dir=MODEL_DIR):
    model1 = joblib.load(Path(model_dir) / "urbanheat_extratrees_lst_v1_fixed.joblib")
    model2 = joblib.load(Path(model_dir) / "urbanheat_spatial_anomaly_hgb_v1_fixed.joblib")
    return model1, model2

def predict_layers(features: pd.DataFrame, model1_bundle=None, model2_bundle=None,
                   aqua_share_fallback=None):
    if model1_bundle is None or model2_bundle is None:
        model1_bundle, model2_bundle = load_models()
    required = {"point_id", "week_start"}
    if not required.issubset(features.columns):
        raise ValueError("Input wajib memiliki point_id dan week_start.")
    if features.duplicated(["point_id", "week_start"]).any():
        raise ValueError("Duplikasi point_id + week_start.")
    data = features.copy()
    if "aqua_share" not in data.columns or data["aqua_share"].isna().any():
        if aqua_share_fallback is None:
            raise ValueError("aqua_share wajib tersedia; jika tidak ada observasi satelit, tentukan fallback secara eksplisit (contoh 0.45 sesuai metadata Model 1).")
        data["aqua_share"] = data.get("aqua_share", pd.Series(index=data.index, dtype=float)).fillna(aqua_share_fallback)
    x1 = data[model1_bundle["features"]]
    x2 = data[model2_bundle["features"]]
    out = data[["point_id", "week_start"]].copy()
    out["predicted_lst_c"] = model1_bundle["model"].predict(x1) - float(model1_bundle["offset_c"])
    out["predicted_anomaly_c"] = model2_bundle["model"].predict(x2)
    # Keep outputs as separate layers; never add anomaly to absolute LST without validation.
    return out
