from supabase import Client

from app.domain.entities.grid_point import GridPoint
from app.domain.repositories.grid_point_repository import (
    GridPointRepository,
)


class SupabaseGridPointRepository(GridPointRepository):

    def __init__(self, client: Client):
        self.client = client

    def list_by_version_code(
        self,
        version_code: str,
    ) -> list[GridPoint] | None:

        # Step 1: Find the dataset version ID.
        version_response = (
            self.client
            .table("urban_heat_dataset_versions")
            .select("id")
            .eq("version_code", version_code)
            .limit(1)
            .execute()
        )

        if not version_response.data:
            return None

        dataset_version_id = version_response.data[0]["id"]

        # Step 2: Retrieve grid points for that dataset version.
        points_response = (
            self.client
            .table("urban_heat_grid_points")
            .select("point_id,latitude,longitude")
            .eq("dataset_version_id", dataset_version_id)
            .order("point_id", desc=False)
            .execute()
        )

        return [
            GridPoint(
                point_id=int(row["point_id"]),
                latitude=float(row["latitude"]),
                longitude=float(row["longitude"]),
            )
            for row in points_response.data
        ]