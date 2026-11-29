from abc import ABC, abstractmethod
from datetime import date

from app.domain.entities.observation import ObservationPage


class ObservationRepository(ABC):

    @abstractmethod
    def list_by_version_code(
        self,
        version_code: str,
        point_id: int | None,
        start_date: date | None,
        end_date: date | None,
        limit: int,
        offset: int,
    ) -> ObservationPage | None:
        pass