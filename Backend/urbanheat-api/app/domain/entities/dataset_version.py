from dataclasses import dataclass
from datetime import date
from typing import Literal


DatasetStatus = Literal[
    "draft",
    "validated",
    "active",
    "archived",
]


@dataclass(frozen=True)
class DatasetVersion:
    version_code: str
    source_filename: str
    period_start: date
    period_end: date
    row_count: int
    grid_count: int
    status: DatasetStatus