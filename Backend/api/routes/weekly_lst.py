"""Weekly district-level LST predictions from ``weekly_lst_prediction``."""

from datetime import date as Date

from fastapi import APIRouter, Depends, HTTPException, Query

from ..dependencies import get_repository
from ..repositories.supabase import WEEKLY_LST_TABLE
from ..schemas import WeeklyLstDistrict, WeeklyLstResponse

router = APIRouter(tags=["weekly-lst"])


def _finite(value: object) -> float | None:
    if value is None:
        return None
    try:
        number = float(value)
    except (TypeError, ValueError):
        return None
    return number if number == number and abs(number) != float("inf") else None


def _int(value: object) -> int | None:
    if value is None:
        return None
    try:
        return int(float(value))
    except (TypeError, ValueError):
        return None


def _parse_date(value: object) -> Date | None:
    if value is None:
        return None
    try:
        return Date.fromisoformat(str(value)[:10])
    except ValueError:
        return None


def _parse_monday(value: str | None) -> Date | None:
    if value is None or not value.strip():
        return None
    try:
        parsed = Date.fromisoformat(value.strip()[:10])
    except ValueError as exc:
        raise HTTPException(
            status_code=422, detail="week must be an ISO date (YYYY-MM-DD)"
        ) from exc
    if parsed.weekday() != 0:
        raise HTTPException(
            status_code=422, detail="week must be a Monday (Monday-based week)"
        )
    return parsed


@router.get("/weekly-lst", response_model=WeeklyLstResponse)
def get_weekly_lst(
    week: str | None = Query(
        default=None,
        description="Monday date, YYYY-MM-DD; omit for the latest stored week",
    ),
    repository=Depends(get_repository),
) -> WeeklyLstResponse:
    target_week = _parse_monday(week)
    rows = repository.fetch_weekly_lst(
        target_week.isoformat() if target_week is not None else None
    )
    available = [
        parsed
        for parsed in (
            _parse_date(item) for item in repository.list_weekly_lst_weeks()
        )
        if parsed is not None
    ]

    districts: list[WeeklyLstDistrict] = []
    ordered = sorted(
        rows, key=lambda item: str(item.get("kecamatan") or "").casefold()
    )
    for row in ordered:
        kecamatan = str(row.get("kecamatan") or "").strip()
        row_week = _parse_date(row.get("week_start"))
        if not kecamatan or row_week is None:
            continue
        raw_version = row.get("model_version")
        districts.append(
            WeeklyLstDistrict(
                kecamatan=kecamatan,
                week_start=row_week,
                n_points=_int(row.get("n_points")),
                predicted_lst_c=_finite(row.get("predicted_lst_c")),
                model_version=(
                    str(raw_version).strip()
                    if raw_version not in (None, "")
                    else None
                ),
            )
        )

    selected_week = target_week
    if selected_week is None:
        selected_week = max(
            (district.week_start for district in districts), default=None
        )

    model_versions = sorted(
        {
            district.model_version
            for district in districts
            if district.model_version
        }
    )
    warnings = [
        "District LST values are weekly predictions; they are separate from the "
        "grid-point Model 1/Model 2 layers."
    ]
    if not districts:
        if target_week is not None:
            warnings.append(
                f"No weekly LST prediction rows for {target_week.isoformat()}."
            )
        else:
            warnings.append("No weekly LST predictions are available.")

    return WeeklyLstResponse(
        week=selected_week,
        source_table=WEEKLY_LST_TABLE,
        districts=districts,
        available_weeks=available,
        model_versions=model_versions,
        warnings=warnings,
    )
