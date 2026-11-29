from abc import ABC, abstractmethod

from app.domain.entities.area_observation_detail import (
    AreaObservationDetail,
)


class AreaDetailRepository(ABC):

    @abstractmethod
    def get_latest_by_point_id(
        self,
        point_id: int,
    ) -> AreaObservationDetail | None:
        pass