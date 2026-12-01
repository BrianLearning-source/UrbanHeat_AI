"""Grid point endpoint using the real Kota Malang grid."""

import math
from datetime import date as Date, datetime
from decimal import Decimal

from fastapi import APIRouter, Depends, HTTPException

from ..dependencies import get_repository
from ..schemas import GridPoint

router = APIRouter(prefix="/points", tags=["points"])


def _jsonable(value: object) -> object:
    if value is None or isinstance(value, (str, int, float, bool)):
        return value
    if isinstance(value, (Date, datetime, Decimal)):
        return str(value)
    return str(value)


@router.get("/{point_id}", response_model=GridPoint)
def get_point(point_id: int, repository=Depends(get_repository)) -> GridPoint:
    row = repository.fetch_point(point_id)
    if not row:
        raise HTTPException(
            status_code=404, detail=f"No grid point found with point_id {point_id}"
        )
    try:
        latitude = float(row["latitude"])
        longitude = float(row["longitude"])
    except (KeyError, TypeError, ValueError) as exc:
        raise HTTPException(
            status_code=422, detail="Grid point has invalid coordinates"
        ) from exc
    if not (math.isfinite(latitude) and math.isfinite(longitude)):
        raise HTTPException(
            status_code=422, detail="Grid point has invalid coordinates"
        )
    return GridPoint(
        point_id=point_id,
        latitude=latitude,
        longitude=longitude,
        columns={key: _jsonable(value) for key, value in row.items()},
    )
