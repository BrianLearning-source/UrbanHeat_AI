from dataclasses import dataclass
from datetime import date


@dataclass(frozen=True)
class Observation:
    id: int
    point_id: int
    observation_date: date

    lst_celsius: float
    ndvi: float
    ndbi: float

    t2m_max: float
    allsky_sfc_sw_dwn: float
    rh2m: float

    is_imputed: bool
    imputation_method: str
    expected_error_c: float

    satellite_source: str | None
    sat_aqua: bool
    sat_terra: bool

    composite_start: date | None
    composite_completed_at: date | None
    composite_age_days: float | None

    ndvi_imputed: bool
    ndbi_imputed: bool


@dataclass(frozen=True)
class ObservationPage:
    items: list[Observation]
    limit: int
    offset: int
    has_more: bool