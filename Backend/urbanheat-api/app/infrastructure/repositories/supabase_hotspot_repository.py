from datetime import date

from supabase import Client

from app.domain.entities.hotspot import HotspotCandidate
from app.domain.repositories.hotspot_repository import (
    HotspotRepository,
)


class SupabaseHotspotRepository(HotspotRepository):

    MAX_LOOKBACK_DATES = 30

    def __init__(self, client: Client):
        self.client = client

    @staticmethod
    def _parse_date(value: str | date) -> date:
        if isinstance(value, date):
            return value

        return date.fromisoformat(value)

    def _get_dataset_version(self) -> dict | None:

        # Priority 1: Active dataset.
        active_response = (
            self.client
            .table("urban_heat_dataset_versions")
            .select("id,version_code,grid_count")
            .eq("status", "active")
            .order("activated_at", desc=True)
            .limit(1)
            .execute()
        )

        if active_response.data:
            return active_response.data[0]

        # Priority 2: Latest validated dataset.
        validated_response = (
            self.client
            .table("urban_heat_dataset_versions")
            .select("id,version_code,grid_count")
            .eq("status", "validated")
            .order("created_at", desc=True)
            .limit(1)
            .execute()
        )

        if validated_response.data:
            return validated_response.data[0]

        return None

    def list_latest_hotspots(
        self,
        limit: int,
    ) -> list[HotspotCandidate] | None:

        # Step 1: Retrieve eligible dataset version.
        version = self._get_dataset_version()

        if version is None:
            return None

        dataset_version_id = version["id"]
        expected_grid_count = int(version["grid_count"])

        if expected_grid_count <= 0:
            return None

        # Step 2: Retrieve all grid coordinates.
        grid_response = (
            self.client
            .table("urban_heat_grid_points")
            .select("point_id,latitude,longitude")
            .eq("dataset_version_id", dataset_version_id)
            .order("point_id", desc=False)
            .limit(expected_grid_count + 1)
            .execute()
        )

        grid_rows = grid_response.data or []

        if len(grid_rows) != expected_grid_count:
            return None

        grid_map = {
            int(row["point_id"]): {
                "latitude": float(row["latitude"]),
                "longitude": float(row["longitude"]),
            }
            for row in grid_rows
        }

        if len(grid_map) != expected_grid_count:
            return None

        expected_point_ids = set(grid_map.keys())

        # Step 3: Find latest observation date.
        latest_response = (
            self.client
            .table("urban_heat_observations")
            .select("observation_date")
            .eq("dataset_version_id", dataset_version_id)
            .order("observation_date", desc=True)
            .limit(1)
            .execute()
        )

        if not latest_response.data:
            return None

        candidate_date = self._parse_date(
            latest_response.data[0]["observation_date"]
        )

        # Step 4: Find latest complete observation date.
        for _ in range(self.MAX_LOOKBACK_DATES):

            observation_response = (
                self.client
                .table("urban_heat_observations")
                .select("point_id,lst_celsius,ndvi,ndbi")
                .eq(
                    "dataset_version_id",
                    dataset_version_id
                )
                .eq(
                    "observation_date",
                    candidate_date.isoformat()
                )
                .order("lst_celsius", desc=True)
                .order("point_id", desc=False)
                .limit(expected_grid_count + 1)
                .execute()
            )

            rows = observation_response.data or []

            actual_point_ids = {
                int(row["point_id"])
                for row in rows
            }

            is_complete = (
                len(rows) == expected_grid_count
                and actual_point_ids == expected_point_ids
            )

            if is_complete:

                # Step 5: Select the hottest grid points.
                candidates = []

                for row in rows[:limit]:

                    point_id = int(row["point_id"])
                    coordinates = grid_map[point_id]

                    candidates.append(
                        HotspotCandidate(
                            point_id=point_id,
                            latitude=coordinates["latitude"],
                            longitude=coordinates["longitude"],
                            lst_celsius=float(row["lst_celsius"]),
                            ndvi=float(row["ndvi"]),
                            ndbi=float(row["ndbi"]),
                        )
                    )

                return candidates

            # Step 6: Check the previous available date.
            previous_response = (
                self.client
                .table("urban_heat_observations")
                .select("observation_date")
                .eq("dataset_version_id", dataset_version_id)
                .lt(
                    "observation_date",
                    candidate_date.isoformat()
                )
                .order("observation_date", desc=True)
                .limit(1)
                .execute()
            )

            if not previous_response.data:
                break

            candidate_date = self._parse_date(
                previous_response.data[0]["observation_date"]
            )

        return None