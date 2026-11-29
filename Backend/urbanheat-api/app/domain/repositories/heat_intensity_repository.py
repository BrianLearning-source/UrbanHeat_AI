from abc import ABC, abstractmethod

from app.domain.entities.citywide_heat_intensity import (
    CitywideHeatIntensity,
)


class HeatIntensityRepository(ABC):

    @abstractmethod
    def get_latest_citywide_average(
        self,
    ) -> CitywideHeatIntensity | None:
        pass