"""Hotspot ranking endpoint derived from authoritative model layer output."""

from fastapi import APIRouter, Depends, Query
from typing import Literal

from ..dependencies import get_model_bundles, get_repository
from ..repositories.supabase import MODEL1_TABLE
from ..schemas import HotspotPoint, HotspotsResponse
from .heatmap import get_heatmap

router = APIRouter(tags=["hotspots"])


@router.get("/hotspots", response_model=HotspotsResponse)
def get_hotspots(
    week: str = Query(..., description="Monday date, YYYY-MM-DD"),
    model: Literal["both", "model1"] = "both",
    limit: int = Query(5, ge=1, le=50),
    repository=Depends(get_repository),
    bundles=Depends(get_model_bundles),
) -> HotspotsResponse:
    heatmap = get_heatmap(
        week=week,
        model=model,
        repository=repository,
        bundles=bundles,
    )
    ranked = [
        point for point in heatmap.points if point.predicted_lst_c is not None
    ]
    ranked.sort(key=lambda point: point.predicted_lst_c, reverse=True)
    source_table = MODEL1_TABLE
    if "model1" in heatmap.layers and heatmap.layers["model1"].source_table:
        source_table = heatmap.layers["model1"].source_table
    city_mean = (
        sum(point.predicted_lst_c for point in ranked) / len(ranked)
        if ranked
        else None
    )
    points = []
    for rank, point in enumerate(ranked[:limit], start=1):
        relation = "not_available"
        if city_mean is not None:
            relation = (
                "above_city_mean"
                if point.predicted_lst_c >= city_mean
                else "below_city_mean"
            )
        points.append(
            HotspotPoint(
                rank=rank,
                point_id=point.point_id,
                latitude=point.latitude,
                longitude=point.longitude,
                predicted_lst_c=point.predicted_lst_c,
                predicted_anomaly_c=point.predicted_anomaly_c,
                relation_to_city_mean=relation,
                source_table=source_table,
            )
        )
    return HotspotsResponse(
        week=heatmap.week,
        weekday=heatmap.weekday,
        model=heatmap.requested_models,
        source_table=source_table,
        grid_points=heatmap.grid_points,
        ranked_points=len(ranked),
        city_mean_lst_c=city_mean,
        points=points,
        warnings=heatmap.warnings,
        dataset_version=heatmap.dataset_version,
        evaluation=heatmap.evaluation,
        quality=heatmap.quality,
        model1_calibration=heatmap.model1_calibration,
    )
