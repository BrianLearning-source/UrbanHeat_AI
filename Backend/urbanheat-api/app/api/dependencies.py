from app.application.use_cases.get_dataset_version import (
    GetDatasetVersionUseCase,
)
from app.infrastructure.database.supabase_client import (
    get_supabase_client,
)
from app.infrastructure.repositories.supabase_dataset_version_repository import (
    SupabaseDatasetVersionRepository,
)
from app.application.use_cases.get_dataset_grid_points import (
    GetDatasetGridPointsUseCase,
)
from app.infrastructure.repositories.supabase_grid_point_repository import (
    SupabaseGridPointRepository,
)
from app.application.use_cases.get_dataset_observations import (
    GetDatasetObservationsUseCase,
)

from app.infrastructure.repositories.supabase_observation_repository import (
    SupabaseObservationRepository,
)
from app.application.use_cases.get_heat_intensity_summary import (
    GetHeatIntensitySummaryUseCase,
)

from app.infrastructure.repositories.supabase_heat_intensity_repository import (
    SupabaseHeatIntensityRepository,
)
from app.application.use_cases.get_hotspots import (
    GetHotspotsUseCase,
)

from app.infrastructure.repositories.supabase_hotspot_repository import (
    SupabaseHotspotRepository,
)
from app.application.use_cases.get_area_detail import (
    GetAreaDetailUseCase,
)

from app.infrastructure.repositories.supabase_area_detail_repository import (
    SupabaseAreaDetailRepository,
)


def get_dataset_version_use_case() -> GetDatasetVersionUseCase:

    repository = SupabaseDatasetVersionRepository(
        get_supabase_client()
    )

    return GetDatasetVersionUseCase(repository)

def get_dataset_grid_points_use_case() -> GetDatasetGridPointsUseCase:

    repository = SupabaseGridPointRepository(
        get_supabase_client()
    )

    return GetDatasetGridPointsUseCase(repository)

def get_dataset_observations_use_case() -> GetDatasetObservationsUseCase:

    repository = SupabaseObservationRepository(
        get_supabase_client()
    )

    return GetDatasetObservationsUseCase(repository)

def get_heat_intensity_summary_use_case() -> GetHeatIntensitySummaryUseCase:

    repository = SupabaseHeatIntensityRepository(
        get_supabase_client()
    )

    return GetHeatIntensitySummaryUseCase(repository)

def get_hotspots_use_case() -> GetHotspotsUseCase:

    repository = SupabaseHotspotRepository(
        get_supabase_client()
    )

    return GetHotspotsUseCase(repository)

def get_area_detail_use_case() -> GetAreaDetailUseCase:

    repository = SupabaseAreaDetailRepository(
        get_supabase_client()
    )

    return GetAreaDetailUseCase(repository)