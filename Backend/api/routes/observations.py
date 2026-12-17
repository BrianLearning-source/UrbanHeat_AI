"""Historical observation endpoint. Observed values are never labelled predictions."""

from datetime import date as Date, datetime
from decimal import Decimal
from typing import Literal

from fastapi import APIRouter, Depends, Query

from ..dependencies import get_repository
from ..repositories.supabase import OBSERVATION_TABLES, RepositoryError
from ..schemas import Observation, ObservationsResponse

router = APIRouter(tags=["observations"])

VALUE_COLUMNS = ("lst", "lst_celsius", "lst_weekly_real", "LST_Celsius", "value")
DATE_COLUMNS = ("date", "observation_date", "week_start")
SOURCE_COLUMNS = ("source", "satellite", "satellites", "provider", "sensor")


def _jsonable(value: object) -> object:
    if value is None or isinstance(value, (str, int, float, bool)):
        return value
    if isinstance(value, (Date, datetime, Decimal)):
        return str(value)
    return str(value)


def _parse_date(value: object) -> Date | None:
    if value is None:
        return None
    try:
        return Date.fromisoformat(str(value)[:10])
    except ValueError:
        return None


def _finite(value: object) -> float | None:
    try:
        number = float(value)
    except (TypeError, ValueError):
        return None
    return number if number == number and abs(number) != float("inf") else None


@router.get("/observations", response_model=ObservationsResponse)
def get_observations(
    source: Literal["urban_heat_observations", "malang_climate_pilot"] = "urban_heat_observations",
    limit: int = Query(200, ge=1, le=1000),
    point_id: int | None = None,
    since: Date | None = None,
    repository=Depends(get_repository),
) -> ObservationsResponse:
    rows, truncated = repository.fetch_observations(
        source_table=source, limit=limit, point_id=point_id, since=since
    )
    needs_coords = any(
        _finite(row.get("point_id")) is not None
        and (_finite(row.get("latitude")) is None or _finite(row.get("longitude")) is None)
        for row in rows
    )
    point_coords: dict[int, tuple[float, float]] = {}
    if needs_coords:
        try:
            grid_rows = repository.fetch_grid_points()
        except RepositoryError:
            grid_rows = repository.fetch_grid_points_from_model_tables()
        for grid_row in grid_rows:
            pid = _finite(grid_row.get("point_id"))
            lat = _finite(grid_row.get("latitude"))
            lon = _finite(grid_row.get("longitude"))
            if pid is not None and lat is not None and lon is not None:
                point_coords[int(pid)] = (lat, lon)

    observations: list[Observation] = []
    for row in rows:
        date_value = next(
            (_parse_date(row[name]) for name in DATE_COLUMNS if name in row),
            None,
        )
        value_column = next((name for name in VALUE_COLUMNS if name in row), None)
        raw_value = row.get(value_column) if value_column else None
        source_value = next(
            (row[name] for name in SOURCE_COLUMNS if name in row and row[name]),
            None,
        )
        parsed_point_id = (
            int(point_id_value)
            if (point_id_value := _finite(row.get("point_id"))) is not None
            else None
        )
        latitude = _finite(row.get("latitude"))
        longitude = _finite(row.get("longitude"))
        if (
            (latitude is None or longitude is None)
            and parsed_point_id is not None
            and parsed_point_id in point_coords
        ):
            grid_lat, grid_lon = point_coords[parsed_point_id]
            latitude = latitude if latitude is not None else grid_lat
            longitude = longitude if longitude is not None else grid_lon
        observations.append(
            Observation(
                date=date_value,
                point_id=parsed_point_id,
                latitude=latitude,
                longitude=longitude,
                value_c=_finite(raw_value),
                value_column=value_column,
                source_table=source,
                source=str(source_value) if source_value is not None else None,
                raw={key: _jsonable(value) for key, value in row.items()},
            )
        )
    return ObservationsResponse(
        source_table=source,
        count=len(observations),
        truncated=truncated,
        rows=observations,
        notes=[
            "Rows are stored observations, not model predictions.",
            f"Read via SELECT from {source}; missing coordinates are enriched "
            "from urban_heat_grid_points by point_id without unit conversion.",
        ],
    )
