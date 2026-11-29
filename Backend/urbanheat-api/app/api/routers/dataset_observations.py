from datetime import date

from fastapi import APIRouter, Depends, Query

from app.api.dependencies import (
    get_dataset_observations_use_case,
)

from app.application.use_cases.get_dataset_observations import (
    GetDatasetObservationsUseCase,
)

from app.errors import ApiError

from app.schemas import (
    DatasetObservationsResponse,
    ObservationResponse,
)


router = APIRouter(
    prefix="/dataset-versions",
    tags=["observations"],
)


@router.get(
    "/{version_code}/observations",
    response_model=DatasetObservationsResponse,
)
def get_dataset_observations(
    version_code: str,

    point_id: int | None = Query(
        default=None,
        ge=1,
        description="Filter observations by grid point ID.",
    ),

    start_date: date | None = Query(
        default=None,
        description="Start date in YYYY-MM-DD format.",
    ),

    end_date: date | None = Query(
        default=None,
        description="End date in YYYY-MM-DD format.",
    ),

    limit: int = Query(
        default=100,
        ge=1,
        le=500,
        description="Maximum number of records per page.",
    ),

    offset: int = Query(
        default=0,
        ge=0,
        description="Number of records to skip.",
    ),

    use_case: GetDatasetObservationsUseCase = Depends(
        get_dataset_observations_use_case
    ),
):

    # Validate date range.
    if (
        start_date is not None
        and end_date is not None
        and start_date > end_date
    ):
        raise ApiError(
            422,
            "INVALID_DATE_RANGE",
            "start_date tidak boleh lebih besar dari end_date.",
        )

    # Execute use case.
    result = use_case.execute(
        version_code=version_code,
        point_id=point_id,
        start_date=start_date,
        end_date=end_date,
        limit=limit,
        offset=offset,
    )

    # Dataset version not found.
    if result is None:
        raise ApiError(
            404,
            "DATASET_VERSION_NOT_FOUND",
            f"Dataset version '{version_code}' tidak ditemukan.",
        )

    # Convert domain entities into API response schemas.
    items = [
        ObservationResponse(
            id=item.id,
            point_id=item.point_id,
            observation_date=item.observation_date,

            lst_celsius=item.lst_celsius,
            ndvi=item.ndvi,
            ndbi=item.ndbi,

            t2m_max=item.t2m_max,
            allsky_sfc_sw_dwn=item.allsky_sfc_sw_dwn,
            rh2m=item.rh2m,

            is_imputed=item.is_imputed,
            imputation_method=item.imputation_method,
            expected_error_c=item.expected_error_c,

            satellite_source=item.satellite_source,
            sat_aqua=item.sat_aqua,
            sat_terra=item.sat_terra,

            composite_start=item.composite_start,
            composite_completed_at=item.composite_completed_at,
            composite_age_days=item.composite_age_days,

            ndvi_imputed=item.ndvi_imputed,
            ndbi_imputed=item.ndbi_imputed,
        )
        for item in result.items
    ]

    return DatasetObservationsResponse(
        version_code=version_code,
        returned_count=len(items),
        limit=result.limit,
        offset=result.offset,
        has_more=result.has_more,
        items=items,
    )