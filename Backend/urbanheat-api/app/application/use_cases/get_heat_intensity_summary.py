from app.domain.entities.citywide_heat_intensity import (
    CitywideHeatIntensity,
)
from app.domain.repositories.heat_intensity_repository import (
    HeatIntensityRepository,
)


class GetHeatIntensitySummaryUseCase:

    def __init__(self, repository: HeatIntensityRepository):
        self.repository = repository

    def execute(self) -> CitywideHeatIntensity | None:
        return self.repository.get_latest_citywide_average()