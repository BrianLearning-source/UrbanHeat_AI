from app.domain.entities.hotspot import HotspotCandidate
from app.domain.repositories.hotspot_repository import (
    HotspotRepository,
)

class GetHotspotsUseCase:

    def __init__(self, repository: HotspotRepository):
        self.repository = repository

    def execute(
        self,
        limit: int = 3,
    ) -> list[HotspotCandidate] | None:

        return self.repository.list_latest_hotspots(limit)