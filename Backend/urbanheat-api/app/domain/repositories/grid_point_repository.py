from abc import ABC, abstractmethod

from app.domain.entities.grid_point import GridPoint


class GridPointRepository(ABC):

    @abstractmethod
    def list_by_version_code(
        self,
        version_code: str,
    ) -> list[GridPoint] | None:
        pass