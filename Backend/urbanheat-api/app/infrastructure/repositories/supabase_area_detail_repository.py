from datetime import date

from supabase import Client

from app.domain.entities.area_observation_detail import (
    AreaObservationDetail,
)
from app.domain.repositories.area_detail_repository import (
    AreaDetailRepository,
)


class SupabaseAreaDetailRepository(AreaDetailRepository):

    MAX_LOOKBACK_DATES = 30

    SELECT_COLUMNS = (
        "point_id,"
        "observation_date,"
        "lst_celsius,"
        "ndvi,"
        "ndbi,"
        "t2m_max,"
        "allsky_sfc_sw_dwn,"
        "rh2m,"
        "is_imputed,"
        "imputation_method,"
        "expected_error_c,"
        "satellite_source,"
        "sat_aqua,"
        "sat_terra"
    )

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

    def get_latest_by_point_id(
        self,
        point_id: int,
    ) -> AreaObservationDetail | None:

        # Step 1: Retrieve eligible dataset version.
        version = self._get_dataset_version()

        if version is None:
            return None

        dataset_version_id = version["id"]
        version_code = version["version_code"]
        expected_grid_count = int(version["grid_count"])

        if expected_grid_count <= 0:
            return None

        # Step 2: Retrieve grid points for this dataset version.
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

        # Check whether the requested point exists.
        coordinates = grid_map.get(point_id)

        if coordinates is None:
            return None

        expected_point_ids = set(grid_map.keys())

        # Step 3: Find the latest available observation date.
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

        # Step 4: Find the latest complete observation date.
        for _ in range(self.MAX_LOOKBACK_DATES):

            observation_response = (
                self.client
                .table("urban_heat_observations")
                .select(self.SELECT_COLUMNS)
                .eq("dataset_version_id", dataset_version_id)
                .eq(
                    "observation_date",
                    candidate_date.isoformat()
                )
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

                # Step 5: Find the requested grid point.
                target = next(
                    (
                        row for row in rows
                        if int(row["point_id"]) == point_id
                    ),
                    None,
                )

                if target is None:
                    return None

                return AreaObservationDetail(
                    point_id=point_id,
                    latitude=coordinates["latitude"],
                    longitude=coordinates["longitude"],

                    observation_date=self._parse_date(
                        target["observation_date"]
                    ),
                    dataset_version=version_code,

                    lst_celsius=float(target["lst_celsius"]),
                    ndvi=float(target["ndvi"]),
                    ndbi=float(target["ndbi"]),

                    t2m_max=float(target["t2m_max"]),
                    allsky_sfc_sw_dwn=float(
                        target["allsky_sfc_sw_dwn"]
                    ),
                    rh2m=float(target["rh2m"]),

                    is_imputed=bool(target["is_imputed"]),
                    imputation_method=target["imputation_method"],
                    expected_error_c=float(
                        target["expected_error_c"]
                    ),

                    satellite_source=target["satellite_source"],
                    sat_aqua=bool(target["sat_aqua"]),
                    sat_terra=bool(target["sat_terra"]),
                )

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