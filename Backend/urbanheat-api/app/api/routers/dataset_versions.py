from fastapi import APIRouter, Depends

from app.api.dependencies import get_dataset_version_use_case
from app.application.use_cases.get_dataset_version import (
    GetDatasetVersionUseCase,
)
from app.errors import ApiError
from app.schemas import DatasetVersionResponse


router = APIRouter(
    prefix="/dataset-versions",
    tags=["datasets"],
)


@router.get(
    "/{version_code}",
    response_model=DatasetVersionResponse,
    responses={
        404: {
            "description": "Dataset version not found",
        }
    },
)
def get_dataset_version(
    version_code: str,
    use_case: GetDatasetVersionUseCase = Depends(
        get_dataset_version_use_case
    ),
):

    dataset = use_case.execute(version_code)

    if dataset is None:
        raise ApiError(
            404,
            "DATASET_VERSION_NOT_FOUND",
            f"Dataset version '{version_code}' tidak ditemukan.",
        )

    return DatasetVersionResponse(
        version_code=dataset.version_code,
        source_filename=dataset.source_filename,
        period_start=dataset.period_start,
        period_end=dataset.period_end,
        row_count=dataset.row_count,
        grid_count=dataset.grid_count,
        status=dataset.status,
    )