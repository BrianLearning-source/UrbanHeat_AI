"""Read-only Supabase repository for UrbanHeat AI.

All operations are SELECT-only. No schema, policy, grant, or record is modified.
"""

from __future__ import annotations

from datetime import date
from typing import Any

import pandas as pd
from supabase import Client, create_client

from ..quality import EVALUATION_END, EVALUATION_START, evaluation_status

MODEL1_TABLE = "urban_heat_ml_weekly_model1_v1_fixed"
MODEL2_TABLE = "urban_heat_ml_weekly_model2_v1_fixed"
GRID_TABLE = "urban_heat_grid_points"
DATASET_VERSION_TABLE = "urban_heat_dataset_versions"
OBSERVATION_TABLES = ("urban_heat_observations", "malang_climate_pilot")
WEEKLY_LST_TABLE = "weekly_lst_prediction"
WEEKLY_LST_POINT_TABLE = "weekly_lst_prediction_point"
MODEL1_WEEK_COLUMN = "week"
MODEL2_WEEK_COLUMN = "week_start"


class RepositoryError(RuntimeError):
    pass


class SupabaseRepository:
    def __init__(
        self,
        url: str,
        key: str,
        active_dataset_version_id: str | None = None,
        allow_validated_fallback: bool = False,
    ) -> None:
        if not url or not key:
            raise RepositoryError("Supabase URL and key are required")
        self._client: Client = create_client(url, key)
        self._active_dataset_version_id = (
            active_dataset_version_id.strip()
            if active_dataset_version_id
            else None
        )
        self._allow_validated_fallback = allow_validated_fallback

    def _select_all(
        self,
        table: str,
        columns: str = "*",
        filters: dict[str, Any] | None = None,
        *,
        order_by: tuple[str, ...],
        page_size: int = 1000,
    ) -> list[dict[str, Any]]:
        if not order_by:
            raise RepositoryError(
                f"Stable ordering is required while reading {table}"
            )
        rows: list[dict[str, Any]] = []
        start = 0
        for _ in range(500):
            query = self._client.table(table).select(columns)
            for column, value in (filters or {}).items():
                query = query.eq(column, value)
            for column in order_by:
                query = query.order(column)
            query = query.range(start, start + page_size - 1)
            try:
                response = query.execute()
            except Exception as exc:
                raise RepositoryError(
                    f"SELECT failed on {table}: {type(exc).__name__}: {exc}"
                ) from exc
            batch = list(getattr(response, "data", None) or [])
            rows.extend(batch)
            if len(batch) < page_size:
                return rows
            start += page_size
        raise RepositoryError(f"Pagination limit reached while reading {table}")

    def check_connectivity(self) -> dict[str, object]:
        try:
            response = (
                self._client.table(MODEL1_TABLE)
                .select("point_id")
                .limit(1)
                .execute()
            )
            getattr(response, "data", None)
            return {"connected": True, "detail": "SELECT probe succeeded"}
        except Exception as exc:
            return {
                "connected": False,
                "detail": f"SELECT probe failed: {type(exc).__name__}: {exc}",
            }

    def active_dataset_version(self) -> dict[str, Any]:
        allow_validated = getattr(self, "_allow_validated_fallback", False)
        filters = (
            {"id": self._active_dataset_version_id}
            if self._active_dataset_version_id
            else {"status": "active"}
        )
        rows = self._select_all(
            DATASET_VERSION_TABLE,
            columns="id,version_code,status,grid_count",
            filters=filters,
            order_by=("id",),
        )
        if len(rows) == 0 and not self._active_dataset_version_id:
            validated_rows = self._select_all(
                DATASET_VERSION_TABLE,
                columns="id,version_code,status,grid_count",
                filters={"status": "validated"},
                order_by=("id",),
            )
            if allow_validated and len(validated_rows) == 1:
                return validated_rows[0]
            if validated_rows:
                codes = ", ".join(
                    str(row.get("version_code") or row.get("id"))
                    for row in validated_rows
                )
                raise RepositoryError(
                    "Dataset-version selection is ambiguous or unavailable: "
                    "expected exactly one active dataset version, found 0. "
                    f"Found {len(validated_rows)} validated dataset version(s) "
                    f"({codes}) not yet activated; set "
                    "ALLOW_VALIDATED_DATASET_FALLBACK=true for local "
                    "development or activate a version in Supabase."
                )
        if len(rows) != 1:
            expected = (
                f"dataset version id {self._active_dataset_version_id}"
                if self._active_dataset_version_id
                else "exactly one active dataset version"
            )
            raise RepositoryError(
                f"Dataset-version selection is ambiguous or unavailable: "
                f"expected {expected}, found {len(rows)}."
            )
        version = rows[0]
        status = str(version.get("status") or "")
        if status != "active" and not (allow_validated and status == "validated"):
            raise RepositoryError(
                f"Configured dataset version {version.get('id')} is not active "
                f"(status='{status}')."
            )
        return version

    def list_weeks(
        self, model: str, point_id: int | None = None
    ) -> list[dict[str, object]]:
        if model == "model1":
            table, week_column = MODEL1_TABLE, MODEL1_WEEK_COLUMN
        elif model == "model2":
            table, week_column = MODEL2_TABLE, MODEL2_WEEK_COLUMN
        else:
            raise RepositoryError(f"Unknown model: {model}")
        active_grid_ids = {
            int(row["point_id"]) for row in self.fetch_grid_points()
        }
        filters = {"point_id": point_id} if point_id is not None else None
        columns = f"{week_column},point_id"
        if model == "model1":
            columns += ",lst_weekly_real"
        else:
            columns += ",label_valid,is_full_week,n_real_days"
        rows = self._select_all(
            table,
            columns=columns,
            filters=filters,
            order_by=(week_column, "point_id"),
        )
        grouped: dict[str, list[dict[str, Any]]] = {}
        seen_keys: set[tuple[int, str]] = set()
        for row in rows:
            try:
                row_point_id = int(row["point_id"])
            except (KeyError, TypeError, ValueError):
                continue
            if row_point_id not in active_grid_ids:
                continue
            week = str(row.get(week_column) or "")[:10]
            if week:
                key = (row_point_id, week)
                if key in seen_keys:
                    raise RepositoryError(
                        f"Duplicate point_id/week values in {table}: "
                        f"{row_point_id}/{week}."
                    )
                seen_keys.add(key)
                grouped.setdefault(week, []).append(row)

        result: list[dict[str, object]] = []
        for week, week_rows in sorted(grouped.items()):
            item: dict[str, object] = {
                "week": week,
                "point_count": len(week_rows),
                "source": table,
                "evaluation_status": evaluation_status(date.fromisoformat(week)),
                "evaluation_period_start": EVALUATION_START,
                "evaluation_period_end": EVALUATION_END,
            }
            if model == "model1":
                valid = sum(
                    1
                    for row in week_rows
                    if row.get("lst_weekly_real") is not None
                )
                item.update(
                    {
                        "complete_points": valid,
                        "incomplete_points": len(week_rows) - valid,
                        "valid_label_points": valid,
                        "invalid_label_points": len(week_rows) - valid,
                        "is_full_week": None,
                        "label_valid": valid == len(week_rows),
                        "n_real_days_min": None,
                    }
                )
            else:
                full = sum(bool(row.get("is_full_week")) for row in week_rows)
                valid = sum(bool(row.get("label_valid")) for row in week_rows)
                n_real_days = [
                    int(row["n_real_days"])
                    for row in week_rows
                    if row.get("n_real_days") is not None
                ]
                item.update(
                    {
                        "complete_points": full,
                        "incomplete_points": len(week_rows) - full,
                        "valid_label_points": valid,
                        "invalid_label_points": len(week_rows) - valid,
                        "is_full_week": (
                            full == len(week_rows)
                            if full in (0, len(week_rows))
                            else None
                        ),
                        "label_valid": (
                            valid == len(week_rows)
                            if valid in (0, len(week_rows))
                            else None
                        ),
                        "n_real_days_min": min(n_real_days) if n_real_days else None,
                    }
                )
            result.append(item)
        return result

    def _fetch_model_rows(
        self,
        model: str,
        week: str,
        features: list[str],
        point_id: int | None = None,
    ) -> pd.DataFrame:
        if model == "model1":
            table, week_column = MODEL1_TABLE, MODEL1_WEEK_COLUMN
            extra = [
                "latitude",
                "longitude",
                "aqua_share",
                "lst_weekly_real",
            ]
        elif model == "model2":
            table, week_column = MODEL2_TABLE, MODEL2_WEEK_COLUMN
            extra = [
                "latitude",
                "longitude",
                "label_valid",
                "is_full_week",
                "n_real_days",
            ]
        else:
            raise RepositoryError(f"Unknown model: {model}")
        columns = list(dict.fromkeys(["point_id", week_column, *extra, *features]))
        filters = {week_column: week}
        if point_id is not None:
            filters["point_id"] = point_id
        rows = self._select_all(
            table,
            columns=",".join(columns),
            filters=filters,
            order_by=(week_column, "point_id"),
        )
        frame = pd.DataFrame(rows)
        if frame.empty:
            return frame
        frame["week_start"] = frame[week_column].astype(str).str[:10]
        if frame.duplicated(["point_id", "week_start"]).any():
            raise RepositoryError(
                f"Duplicate point_id/week values in {table} for week {week}."
            )
        return frame

    def fetch_model1_rows(
        self, week: str, features: list[str], point_id: int | None = None
    ) -> pd.DataFrame:
        return self._fetch_model_rows("model1", week, features, point_id)

    def fetch_model2_rows(
        self, week: str, features: list[str], point_id: int | None = None
    ) -> pd.DataFrame:
        return self._fetch_model_rows("model2", week, features, point_id)

    def fetch_grid_points(self) -> list[dict[str, Any]]:
        version = self.active_dataset_version()
        version_id = str(version["id"])
        rows = self._select_all(
            GRID_TABLE,
            columns="dataset_version_id,point_id,latitude,longitude",
            filters={"dataset_version_id": version_id},
            order_by=("point_id",),
        )
        point_ids: set[int] = set()
        for row in rows:
            try:
                point_id = int(row["point_id"])
            except (KeyError, TypeError, ValueError) as exc:
                raise RepositoryError(
                    f"Invalid point_id in active grid: {row}"
                ) from exc
            if point_id in point_ids:
                raise RepositoryError(
                    f"Duplicate point_id {point_id} in active dataset version."
                )
            point_ids.add(point_id)
        expected_count = version.get("grid_count")
        if expected_count is not None and int(expected_count) != len(rows):
            raise RepositoryError(
                f"Active dataset version grid_count={expected_count} "
                f"does not match {len(rows)} grid rows."
            )
        return rows

    def fetch_grid_points_from_model_tables(self) -> list[dict[str, Any]]:
        rows: dict[int, dict[str, Any]] = {}
        for table, week_column in (
            (MODEL1_TABLE, MODEL1_WEEK_COLUMN),
            (MODEL2_TABLE, MODEL2_WEEK_COLUMN),
        ):
            for row in self._select_all(
                table,
                columns="point_id,latitude,longitude",
                order_by=(week_column, "point_id"),
            ):
                try:
                    point_id = int(row["point_id"])
                    latitude = float(row["latitude"])
                    longitude = float(row["longitude"])
                except (KeyError, TypeError, ValueError):
                    continue
                rows.setdefault(
                    point_id,
                    {
                        "point_id": point_id,
                        "latitude": latitude,
                        "longitude": longitude,
                    },
                )
        return [rows[point_id] for point_id in sorted(rows)]

    def fetch_point(self, point_id: int) -> dict[str, Any] | None:
        version = self.active_dataset_version()
        rows = self._select_all(
            GRID_TABLE,
            filters={
                "dataset_version_id": str(version["id"]),
                "point_id": point_id,
            },
            order_by=("point_id",),
            page_size=2,
        )
        return rows[0] if rows else None

    def fetch_observations(
        self,
        source_table: str = OBSERVATION_TABLES[0],
        limit: int = 200,
        point_id: int | None = None,
        since: date | None = None,
    ) -> tuple[list[dict[str, Any]], bool]:
        if source_table not in OBSERVATION_TABLES:
            raise RepositoryError(f"Unsupported observation table: {source_table}")
        try:
            sample_response = (
                self._client.table(source_table).select("*").limit(1).execute()
            )
        except Exception as exc:
            raise RepositoryError(
                f"SELECT failed on {source_table}: {type(exc).__name__}: {exc}"
            ) from exc
        sample = list(getattr(sample_response, "data", None) or [])
        columns = list(sample[0].keys()) if sample else []
        date_column = next(
            (
                name
                for name in ("date", "observation_date", "week_start")
                if name in columns
            ),
            None,
        )
        query = self._client.table(source_table).select("*")
        if point_id is not None and "point_id" in columns:
            query = query.eq("point_id", point_id)
        if since is not None and date_column:
            query = query.gte(date_column, since.isoformat())
        order_columns: list[tuple[str, bool]] = []
        if date_column:
            order_columns.append((date_column, True))
        for column in ("dataset_version_id", "point_id", "id"):
            if column in columns and column != date_column:
                order_columns.append((column, False))
        for column, descending in order_columns:
            query = query.order(column, desc=descending)
        query = query.limit(limit)
        try:
            response = query.execute()
        except Exception as exc:
            raise RepositoryError(
                f"SELECT failed on {source_table}: {type(exc).__name__}: {exc}"
            ) from exc
        rows = list(getattr(response, "data", None) or [])
        return rows, len(rows) >= limit

    def fetch_weekly_lst(
        self, week: str | None = None
    ) -> list[dict[str, Any]]:
        """Read weekly district LST predictions, optionally for one Monday week.

        When ``week`` is omitted, only rows for the latest stored week are returned.
        """
        filters = {"week_start": week} if week is not None else None
        rows = self._select_all(
            WEEKLY_LST_TABLE,
            columns="kecamatan,week_start,n_points,predicted_lst_c,model_version",
            filters=filters,
            order_by=("week_start",),
        )
        if week is not None or not rows:
            return rows
        latest = max(str(row.get("week_start") or "")[:10] for row in rows)
        return [
            row for row in rows if str(row.get("week_start") or "")[:10] == latest
        ]

    def list_weekly_lst_weeks(self) -> list[str]:
        rows = self._select_all(
            WEEKLY_LST_TABLE,
            columns="week_start",
            order_by=("week_start",),
        )
        return sorted(
            {
                str(row.get("week_start") or "")[:10]
                for row in rows
                if row.get("week_start")
            }
        )

    def fetch_weekly_lst_points(
        self, week: str, point_id: int | None = None
    ) -> list[dict[str, Any]]:
        filters: dict[str, Any] = {"week_start": week}
        if point_id is not None:
            filters["point_id"] = point_id
        base_columns = (
            "point_id,kecamatan,week_start,latitude,longitude,"
            "predicted_lst_c,model_version"
        )
        try:
            return self._select_all(
                WEEKLY_LST_POINT_TABLE,
                columns=f"{base_columns},ndvi,ndbi",
                filters=filters,
                order_by=("point_id",),
            )
        except RepositoryError:
            return self._select_all(
                WEEKLY_LST_POINT_TABLE,
                columns=base_columns,
                filters=filters,
                order_by=("point_id",),
            )

    def list_weekly_lst_point_weeks(self) -> list[str]:
        rows = self._select_all(
            WEEKLY_LST_POINT_TABLE,
            columns="week_start",
            order_by=("week_start",),
        )
        return sorted(
            {
                str(row.get("week_start") or "")[:10]
                for row in rows
                if row.get("week_start")
            }
        )
