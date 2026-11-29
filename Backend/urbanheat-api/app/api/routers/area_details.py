from fastapi import APIRouter, Depends

from app.api.dependencies import (
    get_area_detail_use_case,
)

from app.application.use_cases.get_area_detail import (
    GetAreaDetailUseCase,
)

from app.errors import ApiError

from app.schemas import (
    AreaDetailResponse,
    Dimension,
    Indicator,
)


router = APIRouter(
    prefix="/areas",
    tags=["areas"],
)


def build_area_indicators(result) -> list[Indicator]:

    return [
        Indicator(
            title="Land Surface Temperature",
            subtitle="Latest complete observation",
            value=f"{result.lst_celsius:.2f}",
            value_subtitle="°C",
        ),
        Indicator(
            title="NDVI (Vegetation Index)",
            subtitle="Normalized Difference Vegetation Index",
            value=f"{result.ndvi:.3f}",
        ),
        Indicator(
            title="NDBI (Built-up Index)",
            subtitle="Normalized Difference Built-up Index",
            value=f"{result.ndbi:.3f}",
        ),
        Indicator(
            title="Maximum Air Temperature",
            subtitle="T2M_MAX",
            value=f"{result.t2m_max:.2f}",
            value_subtitle="°C",
        ),
        Indicator(
            title="Relative Humidity",
            subtitle="RH2M",
            value=f"{result.rh2m:.2f}",
            value_subtitle="%",
        ),
        Indicator(
            title="Surface Solar Radiation",
            subtitle="ALLSKY_SFC_SW_DWN",
            value=f"{result.allsky_sfc_sw_dwn:.4f}",
        ),
        Indicator(
            title="Observation Quality",
            subtitle=result.imputation_method,
            value="IMPUTED" if result.is_imputed else "MEASURED",
            value_subtitle=(
                f"Expected error: {result.expected_error_c:.3f} °C"
            ),
        ),
        Indicator(
            title="Satellite Source",
            subtitle="Available satellite observations",
            value=result.satellite_source or "Not specified",
            value_subtitle=(
                f"Aqua: {'Yes' if result.sat_aqua else 'No'} | "
                f"Terra: {'Yes' if result.sat_terra else 'No'}"
            ),
        ),
    ]


def build_area_dimensions(result) -> list[Dimension]:

    dimensions = []

    # NDVI dimension.
    if result.ndvi < 0.3:
        ndvi_badge = "Low Coverage"
        ndvi_description = (
            "Sparse vegetation limits shade and evaporative cooling "
            "in this area."
        )
    elif result.ndvi < 0.5:
        ndvi_badge = "Moderate Coverage"
        ndvi_description = (
            "Some vegetation is present, but cooling benefit is partial."
        )
    else:
        ndvi_badge = "Healthy Coverage"
        ndvi_description = (
            "Good vegetation cover helps moderate surface temperature."
        )

    dimensions.append(
        Dimension(
            title="Vegetation Density",
            subtitle=f"NDVI Index: {result.ndvi:.2f}",
            badge=ndvi_badge,
            description=ndvi_description,
        )
    )

    # NDBI dimension.
    if result.ndbi >= 0.5:
        ndbi_badge = "High Density"
        ndbi_description = (
            "Dense built-up surfaces may absorb and retain more heat."
        )
    elif result.ndbi >= 0.3:
        ndbi_badge = "Moderate Density"
        ndbi_description = (
            "A mix of built-up and open surfaces indicates moderate "
            "built-up density."
        )
    else:
        ndbi_badge = "Low Density"
        ndbi_description = (
            "The NDBI value indicates relatively limited built-up "
            "surface characteristics."
        )

    dimensions.append(
        Dimension(
            title="Built-up Surface",
            subtitle=f"NDBI Index: {result.ndbi:.2f}",
            badge=ndbi_badge,
            description=ndbi_description,
        )
    )

    return dimensions


@router.get(
    "/{grid_id}",
    response_model=AreaDetailResponse,
)
def get_area_detail(
    grid_id: str,
    use_case: GetAreaDetailUseCase = Depends(
        get_area_detail_use_case
    ),
):

    # Grid ID now uses the numeric point_id from Supabase.
    try:
        point_id = int(grid_id)

        if point_id < 1:
            raise ValueError

    except ValueError:
        raise ApiError(
            404,
            "AREA_NOT_FOUND",
            f"Area '{grid_id}' tidak ditemukan.",
        )

    # Execute use case.
    result = use_case.execute(point_id)

    if result is None:
        raise ApiError(
            404,
            "AREA_NOT_FOUND",
            f"Grid point '{grid_id}' tidak ditemukan.",
        )

    # Build actual observation indicators.
    indicators = build_area_indicators(result)

    # Build descriptive dimensions from observed NDVI and NDBI.
    dimensions = build_area_dimensions(result)

    return AreaDetailResponse(
        grid_id=str(result.point_id),

        indicators=indicators,

        # No SHAP/model contribution available yet.
        factors=[],
        mitigations=[],

        dimensions=dimensions,

        is_dummy=False,
        source="observations",

        dataset_version=result.dataset_version,
        observation_date=result.observation_date,

        explanation_available=False,
    )