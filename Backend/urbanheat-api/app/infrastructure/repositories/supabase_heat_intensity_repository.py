from datetime import date

from supabase import Client

from app.domain.entities.citywide_heat_intensity import (
    CitywideHeatIntensity,
)
from app.domain.repositories.heat_intensity_repository import (
    HeatIntensityRepository,
)


class SupabaseHeatIntensityRepository(HeatIntensityRepository):

    MAX_LOOKBACK_DATES = 30

    def __init__(self, client: Client):
        self.client = client

    @staticmethod
    def _parse_date(value: str | date) -> date:
        if isinstance(value, date):
            return value

        return date.fromisoformat(value)

    def _get_dataset_version(self) -> dict | None:

        # Priority 1: Use active dataset.
        active_response = (
            self.client
            .table("urban_heat_dataset_versions")
            .select("id,version_code,grid_count,status")
            .eq("status", "active")
            .order("activated_at", desc=True)
            .limit(1)
            .execute()
        )

        if active_response.data:
            return active_response.data[0]

        # Priority 2: Fallback to the latest validated dataset.
        validated_response = (
            self.client
            .table("urban_heat_dataset_versions")
            .select("id,version_code,grid_count,status")
            .eq("status", "validated")
            .order("created_at", desc=True)
            .limit(1)
            .execute()
        )

        if validated_response.data:
            return validated_response.data[0]

        return None

    def get_latest_citywide_average(
        self,
    ) -> CitywideHeatIntensity | None:

        # Step 1: Retrieve an eligible dataset version.
        version = self._get_dataset_version()

        if version is None:
            return None

        dataset_version_id = version["id"]
        version_code = version["version_code"]
        expected_grid_count = int(version["grid_count"])

        if expected_grid_count <= 0:
            return None

        # Step 2: Find the latest available observation date.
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

        # Step 3: Find the latest date with complete grid coverage.
        for _ in range(self.MAX_LOOKBACK_DATES):

            observations_response = (
                self.client
                .table("urban_heat_observations")
                .select(
                    "point_id,lst_celsius,is_imputed"
                )
                .eq(
                    "dataset_version_id",
                    dataset_version_id
                )
                .eq(
                    "observation_date",
                    candidate_date.isoformat()
                )
                .order("point_id", desc=False)
                .limit(expected_grid_count + 1)
                .execute()
            )

            rows = observations_response.data or []

            unique_points = {
                int(row["point_id"])
                for row in rows
            }

            # Accept only complete and unique grid coverage.
            if (
                len(rows) == expected_grid_count
                and len(unique_points) == expected_grid_count
            ):

                temperatures = [
                    float(row["lst_celsius"])
                    for row in rows
                ]

                imputed_count = sum(
                    1
                    for row in rows
                    if row["is_imputed"]
                )

                measured_count = (
                    len(rows) - imputed_count
                )

                average_lst = sum(temperatures) / len(temperatures)

                return CitywideHeatIntensity(
                    lst_celsius=round(average_lst, 2),
                    dataset_version=version_code,
                    observation_date=candidate_date,
                    observation_count=len(rows),
                    measured_count=measured_count,
                    imputed_count=imputed_count,
                    calculation_version="observation-mean-v1",
                )

            # Step 4: Check the previous available observation date.
            previous_response = (
                self.client
                .table("urban_heat_observations")
                .select("observation_date")
                .eq(
                    "dataset_version_id",
                    dataset_version_id
                )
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

        # No complete observation date found within the lookback.
        return None