from datetime import date

from supabase import Client

from app.domain.entities.dataset_version import DatasetVersion
from app.domain.repositories.dataset_version_repository import (
    DatasetVersionRepository,
)


class SupabaseDatasetVersionRepository(
    DatasetVersionRepository
):

    def __init__(self, client: Client):
        self.client = client

    def get_by_version_code(
        self,
        version_code: str,
    ) -> DatasetVersion | None:

        response = (
            self.client
            .table("urban_heat_dataset_versions")
            .select(
                "version_code,"
                "source_filename,"
                "period_start,"
                "period_end,"
                "row_count,"
                "grid_count,"
                "status"
            )
            .eq("version_code", version_code)
            .limit(1)
            .execute()
        )

        if not response.data:
            return None

        row = response.data[0]

        return DatasetVersion(
            version_code=row["version_code"],
            source_filename=row["source_filename"],
            period_start=date.fromisoformat(
                row["period_start"]
            ),
            period_end=date.fromisoformat(
                row["period_end"]
            ),
            row_count=row["row_count"],
            grid_count=row["grid_count"],
            status=row["status"],
        )