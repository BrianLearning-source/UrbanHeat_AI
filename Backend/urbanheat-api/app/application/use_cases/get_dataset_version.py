from app.domain.entities.dataset_version import DatasetVersion
from app.domain.repositories.dataset_version_repository import (
    DatasetVersionRepository,
)


class GetDatasetVersionUseCase:

    def __init__(
        self,
        repository: DatasetVersionRepository,
    ):
        self.repository = repository

    def execute(
        self,
        version_code: str,
    ) -> DatasetVersion | None:

        return self.repository.get_by_version_code(
            version_code
        )