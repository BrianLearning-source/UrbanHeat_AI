"""Rule-based mitigation suggestions from v1 prediction inputs.

The rules only use values that `/predict` reports; they are not SHAP
attributions and do not claim measured temperature reductions.
"""

from fastapi import APIRouter, Depends, Query

from ..dependencies import get_model_bundles, get_repository
from ..schemas import (
    MitigationSuggestion,
    MitigationsResponse,
    PredictRequest,
    PredictResponse,
)
from .heatmap import _parse_week
from .predict import predict as run_prediction

router = APIRouter(tags=["mitigations"])

NDVI_LOW = 0.40
NDBI_HIGH = -0.05
LST_HIGH_C = 31.0


def _number(value: object) -> float | None:
    if value is None:
        return None
    try:
        number = float(value)
    except (TypeError, ValueError):
        return None
    return number if number == number and abs(number) != float("inf") else None


def build_suggestions(
    prediction: PredictResponse,
) -> list[MitigationSuggestion]:
    values = prediction.model1.feature_values or {}
    ndvi = _number(values.get("ndvi"))
    ndbi = _number(values.get("ndbi"))
    lst = prediction.model1.value_c
    found: list[MitigationSuggestion] = []

    if ndvi is not None and ndvi < NDVI_LOW:
        found.append(
            MitigationSuggestion(
                category="Greening",
                title="Increase shaded vegetation",
                target="Low-vegetation areas of this grid",
                impact="Not quantified",
                description="General planning option; no measured relief is claimed.",
                badge=f"Low vegetation (NDVI < {NDVI_LOW:.2f})",
                details=(
                    f"NDVI {ndvi:.2f} is below {NDVI_LOW:.2f}; consider shade "
                    "trees and vegetated strips along exposed walkways."
                ),
            )
        )

    if ndbi is not None and ndbi >= NDBI_HIGH:
        found.append(
            MitigationSuggestion(
                category="Roofing",
                title="Use reflective or cool roofing",
                target="Built-up surfaces of this grid",
                impact="Not quantified",
                description="General planning option; no measured relief is claimed.",
                badge=f"Dense built-up surface (NDBI >= {NDBI_HIGH:.2f})",
                details=(
                    f"NDBI {ndbi:.2f} is at or above {NDBI_HIGH:.2f}; consider "
                    "reflective roof coatings on large rooftops."
                ),
            )
        )

    if lst is not None and lst >= LST_HIGH_C:
        found.append(
            MitigationSuggestion(
                category="Shading",
                title="Add shade along walking routes",
                target="Exposed pedestrian routes of this grid",
                impact="Not quantified",
                description="General planning option; no measured relief is claimed.",
                badge=f"High predicted LST (>= {LST_HIGH_C:.1f} °C)",
                details=(
                    f"Predicted LST {lst:.2f} °C is at or above "
                    f"{LST_HIGH_C:.1f} °C; consider shade trees or canopies "
                    "on exposed routes."
                ),
            )
        )

    return found


@router.get("/mitigations", response_model=MitigationsResponse)
def get_mitigations(
    point_id: int = Query(..., ge=1),
    week: str = Query(..., description="Monday date, YYYY-MM-DD"),
    repository=Depends(get_repository),
    bundles=Depends(get_model_bundles),
) -> MitigationsResponse:
    target_week = _parse_week(week)
    prediction = run_prediction(
        PredictRequest(point_id=point_id, week_start=target_week),
        repository=repository,
        bundles=bundles,
    )
    values = prediction.model1.feature_values or {}
    suggestions = build_suggestions(prediction)
    notes = [
        "Rule-based planning suggestions only; not SHAP and no measured "
        "temperature reduction is claimed.",
        (
            f"Thresholds: NDVI < {NDVI_LOW:.2f}, NDBI >= {NDBI_HIGH:.2f}, "
            f"predicted LST >= {LST_HIGH_C:.1f} °C."
        ),
    ]
    if not values:
        notes.append(
            "Feature values are not stored for v2 weekly point predictions; "
            "only the predicted LST rule can be evaluated."
        )
    if not suggestions:
        notes.append("No rule matched this point and week.")
    return MitigationsResponse(
        point_id=point_id,
        week_start=target_week,
        model_version=prediction.model1.model_version,
        basis="rule_based_v1_features" if values else "predicted_lst_only",
        feature_values=values,
        mitigations=suggestions,
        notes=notes,
    )
