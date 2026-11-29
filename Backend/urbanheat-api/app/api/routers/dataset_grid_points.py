from fastapi import APIRouter, Depends

from app.api.dependencies import (
    get_dataset_grid_points_use_case,
)
from app.application.use_cases.get_dataset_grid_points import (
    GetDatasetGridPointsUseCase,
)
from app.errors import ApiError
from app.schemas import (
    DatasetGridPointsResponse,
    GridPointResponse,
)


router = APIRouter(
    prefix="/dataset-versions",
    tags=["datasets"],
)


@router.get(
    "/{version_code}/grid-points",
    response_model=DatasetGridPointsResponse,
)
def get_dataset_grid_points(
    version_code: str,
    use_case: GetDatasetGridPointsUseCase = Depends(
        get_dataset_grid_points_use_case
    ),
):

    grid_points = use_case.execute(version_code)

    if grid_points is None:
        raise ApiError(
            404,
            "DATASET_VERSION_NOT_FOUND",
            f"Dataset version '{version_code}' tidak ditemukan.",
        )

    items = [
        GridPointResponse(
            point_id=point.point_id,
            latitude=point.latitude,
            longitude=point.longitude,
        )
        for point in grid_points
    ]

    return DatasetGridPointsResponse(
        version_code=version_code,
        total_points=len(items),
        items=items,
    )