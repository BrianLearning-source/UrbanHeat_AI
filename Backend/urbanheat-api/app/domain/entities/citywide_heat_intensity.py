from dataclasses import dataclass
from datetime import date


@dataclass(frozen=True)
class CitywideHeatIntensity:
    lst_celsius: float
    dataset_version: str
    observation_date: date
    observation_count: int
    measured_count: int
    imputed_count: int
    calculation_version: str