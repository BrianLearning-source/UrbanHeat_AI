from dataclasses import dataclass

@dataclass(frozen=True)
class GridPoint:
    point_id: int
    latitude: float
    longitude: float