from abc import ABC, abstractmethod

from app.domain.entities.dataset_version import DatasetVersion


class DatasetVersionRepository(ABC):

    @abstractmethod
    def get_by_version_code(
        self,
        version_code: str,
    ) -> DatasetVersion | None:
        pass