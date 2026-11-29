from dataclasses import dataclass
from datetime import date


@dataclass(frozen=True)
class AreaObservationDetail:
    point_id: int
    latitude: float
    longitude: float

    observation_date: date
    dataset_version: str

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