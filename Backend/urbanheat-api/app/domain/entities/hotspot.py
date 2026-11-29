from dataclasses import dataclass

@dataclass(frozen=True)
class HotspotCandidate:
    point_id: int
    latitude: float
    longitude: float
    lst_celsius: float
    ndvi: float
    ndbi: float