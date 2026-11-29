from datetime import date

from app.domain.entities.observation import ObservationPage
from app.domain.repositories.observation_repository import (
    ObservationRepository,
)


class GetDatasetObservationsUseCase:

    def __init__(self, repository: ObservationRepository):
        self.repository = repository

    def execute(
        self,
        version_code: str,
        point_id: int | None,
        start_date: date | None,
        end_date: date | None,
        limit: int,
        offset: int,
    ) -> ObservationPage | None:

        return self.repository.list_by_version_code(
            version_code=version_code,
            point_id=point_id,
            start_date=start_date,
            end_date=end_date,
            limit=limit,
            offset=offset,
        )