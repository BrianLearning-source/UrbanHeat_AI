from app.domain.entities.area_observation_detail import (
    AreaObservationDetail,
)
from app.domain.repositories.area_detail_repository import (
    AreaDetailRepository,
)


class GetAreaDetailUseCase:

    def __init__(self, repository: AreaDetailRepository):
        self.repository = repository

    def execute(
        self,
        point_id: int,
    ) -> AreaObservationDetail | None:

        return self.repository.get_latest_by_point_id(
            point_id
        )