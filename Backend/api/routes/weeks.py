"""Available Monday-based weeks from the authoritative model source tables."""

from datetime import date as Date
from typing import Literal

from fastapi import APIRouter, Depends

from ..dependencies import get_repository
from ..repositories.supabase import RepositoryError
from ..schemas import WeekAvailability, WeeksResponse

router = APIRouter(prefix="/weeks", tags=["weeks"])


@router.get("/available", response_model=WeeksResponse)
def available_weeks(
    model: Literal["both", "model1", "model2"] = "both",
    point_id: int | None = None,
    repository=Depends(get_repository),
) -> WeeksResponse:
    requested = ["model1", "model2"] if model == "both" else [model]
    weeks: dict[str, list[WeekAvailability]] = {}
    notes: list[str] = []

    for name in requested:
        rows = repository.list_weeks(name, point_id)
        weeks[name] = [WeekAvailability(**row) for row in rows]
        week_column = "week" if name == "model1" else "week_start"
        notes.append(f"{name}: {week_column} from its own source table")

    v2_weeks: list[Date] = []
    try:
        for value in repository.list_weekly_lst_point_weeks():
            try:
                v2_weeks.append(Date.fromisoformat(str(value)[:10]))
            except ValueError:
                continue
    except (RepositoryError, AttributeError):
        v2_weeks = []

    shared: list | None = None
    if model == "both":
        set1 = {item.week for item in weeks.get("model1", [])}
        set2 = {item.week for item in weeks.get("model2", [])}
        shared = sorted(set1 & set2 | set(v2_weeks))
        if v2_weeks:
            notes.append(
                "Shared weeks combine the v1 model intersection and weekly "
                "point predictions from weekly_lst_prediction_point (Model 1 v1)."
            )
        else:
            notes.append(
                "Shared weeks are the calculated intersection; the model periods differ."
            )

    return WeeksResponse(
        requested_model=model,
        point_id=point_id,
        weeks=weeks,
        shared_weeks=shared,
        notes=notes,
    )
