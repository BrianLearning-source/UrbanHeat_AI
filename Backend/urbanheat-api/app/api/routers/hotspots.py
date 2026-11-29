from fastapi import APIRouter, Depends, Query

from app import config

from app.api.dependencies import get_hotspots_use_case

from app.application.use_cases.get_hotspots import (
    GetHotspotsUseCase,
)

from app.errors import ApiError

from app.schemas import Hotspot, HotspotsResponse


router = APIRouter(
    prefix="/hotspots",
    tags=["areas"],
)


@router.get(
    "",
    response_model=HotspotsResponse,
)
def get_hotspots(
    limit: int = Query(
        default=3,
        ge=1,
        le=50,
        description="Maximum number of hottest grid points.",
    ),
    use_case: GetHotspotsUseCase = Depends(
        get_hotspots_use_case
    ),
):

    candidates = use_case.execute(limit)

    if candidates is None:
        raise ApiError(
            503,
            "HOTSPOTS_DATA_UNAVAILABLE",
            "Tidak ditemukan observasi lengkap untuk menghasilkan hotspot.",
        )

    hotspots = []

    for rank, candidate in enumerate(candidates, start=1):

        risk_level = config.risk_level_from_lst(
            candidate.lst_celsius
        )

        status_map = {
            "HIGH": "POTENTIAL HOTSPOT",
            "ELEVATED": "ELEVATED RISK",
            "MODERATE": "MODERATE HEAT",
            "LOW": "MONITORING",
        }

        hotspots.append(
            Hotspot(
                rank=rank,
                grid_id=str(candidate.point_id),
                title=f"Grid Point {candidate.point_id}",
                district="Kota Malang",
                tag=f"{risk_level} LST",
                temp_celsius=candidate.lst_celsius,
                status=status_map[risk_level],
                risk_level=risk_level,
                latitude=candidate.latitude,
                longitude=candidate.longitude,
            )
        )

    return HotspotsResponse(
        hotspots=hotspots,
        is_dummy=False,
    )