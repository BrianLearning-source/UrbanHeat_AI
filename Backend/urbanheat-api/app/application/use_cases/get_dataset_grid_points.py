from app.domain.entities.grid_point import GridPoint
from app.domain.repositories.grid_point_repository import (
    GridPointRepository,
)

class GetDatasetGridPointsUseCase:

    def __init__(self, repository: GridPointRepository):
        self.repository = repository

    def execute(
        self,
        version_code: str,
    ) -> list[GridPoint] | None:

        return self.repository.list_by_version_code(
            version_code
        )