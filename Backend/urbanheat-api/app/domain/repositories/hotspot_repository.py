from abc import ABC, abstractmethod

from app.domain.entities.hotspot import HotspotCandidate


class HotspotRepository(ABC):

    @abstractmethod
    def list_latest_hotspots(
        self,
        limit: int,
    ) -> list[HotspotCandidate] | None:
        pass