from datetime import date

from supabase import Client

from app.domain.entities.observation import (
    Observation,
    ObservationPage,
)
from app.domain.repositories.observation_repository import (
    ObservationRepository,
)


class SupabaseObservationRepository(ObservationRepository):

    SELECT_COLUMNS = (
        "id,"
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
        "sat_terra,"
        "composite_start,"
        "composite_completed_at,"
        "composite_age_days,"
        "ndvi_imputed,"
        "ndbi_imputed"
    )

    def __init__(self, client: Client):
        self.client = client

    @staticmethod
    def _parse_date(value: str | None) -> date | None:

        if value is None:
            return None

        if isinstance(value, date):
            return value

        return date.fromisoformat(value)

    def list_by_version_code(
        self,
        version_code: str,
        point_id: int | None,
        start_date: date | None,
        end_date: date | None,
        limit: int,
        offset: int,
    ) -> ObservationPage | None:

        # Step 1: Retrieve dataset version ID.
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

        # Step 2: Build observation query.
        query = (
            self.client
            .table("urban_heat_observations")
            .select(self.SELECT_COLUMNS)
            .eq("dataset_version_id", dataset_version_id)
        )

        # Optional filters.
        if point_id is not None:
            query = query.eq("point_id", point_id)

        if start_date is not None:
            query = query.gte(
                "observation_date",
                start_date.isoformat()
            )

        if end_date is not None:
            query = query.lte(
                "observation_date",
                end_date.isoformat()
            )

        # Step 3: Apply deterministic ordering and pagination.
        response = (
            query
            .order("observation_date", desc=False)
            .order("point_id", desc=False)
            .range(offset, offset + limit)
            .execute()
        )

        rows = response.data or []

        # Step 4: Detect whether another page exists.
        has_more = len(rows) > limit

        # Only return the requested number of records.
        rows = rows[:limit]

        # Step 5: Convert database records into domain entities.
        observations = [
            Observation(
                id=int(row["id"]),
                point_id=int(row["point_id"]),
                observation_date=self._parse_date(
                    row["observation_date"]
                ),

                lst_celsius=float(row["lst_celsius"]),
                ndvi=float(row["ndvi"]),
                ndbi=float(row["ndbi"]),

                t2m_max=float(row["t2m_max"]),
                allsky_sfc_sw_dwn=float(
                    row["allsky_sfc_sw_dwn"]
                ),
                rh2m=float(row["rh2m"]),

                is_imputed=bool(row["is_imputed"]),
                imputation_method=row["imputation_method"],
                expected_error_c=float(row["expected_error_c"]),

                satellite_source=row["satellite_source"],
                sat_aqua=bool(row["sat_aqua"]),
                sat_terra=bool(row["sat_terra"]),

                composite_start=self._parse_date(
                    row["composite_start"]
                ),
                composite_completed_at=self._parse_date(
                    row["composite_completed_at"]
                ),
                composite_age_days=(
                    float(row["composite_age_days"])
                    if row["composite_age_days"] is not None
                    else None
                ),

                ndvi_imputed=bool(row["ndvi_imputed"]),
                ndbi_imputed=bool(row["ndbi_imputed"]),
            )
            for row in rows
        ]

        return ObservationPage(
            items=observations,
            limit=limit,
            offset=offset,
            has_more=has_more,
        )