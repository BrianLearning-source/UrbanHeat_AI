"""Import a weekly feature CSV into the Supabase model archive tables.

Usage (from the Backend folder):

    python scripts/import_weekly_archive.py --csv weekly_model1.csv --layer model1
    python scripts/import_weekly_archive.py --csv weekly_model2.csv --layer model2 --dry-run

The script reads SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY (or SUPABASE_KEY)
from Backend/.env through api.config.settings.
"""

from __future__ import annotations

import argparse
import sys
from pathlib import Path

import pandas as pd

BACKEND_DIR = Path(__file__).resolve().parent.parent
if str(BACKEND_DIR) not in sys.path:
    sys.path.insert(0, str(BACKEND_DIR))

from api.config import settings  # noqa: E402

TABLE_COLUMNS = {
    "model1": {
        "table": "urban_heat_ml_weekly_model1_v1_fixed",
        "week": "week",
        "columns": [
            "point_id",
            "week",
            "latitude",
            "longitude",
            "ndvi",
            "ndbi",
            "aqua_share",
            "doy_sin",
            "doy_cos",
            "lst_weekly_real",
        ],
    },
    "model2": {
        "table": "urban_heat_ml_weekly_model2_v1_fixed",
        "week": "week_start",
        "columns": [
            "point_id",
            "week_start",
            "latitude",
            "longitude",
            "ndvi",
            "ndbi",
            "ndvi_ndbi_diff",
            "ndvi_x_ndbi",
            "T2M_MAX",
            "ALLSKY_SFC_SW_DWN",
            "RH2M",
            "rad_rh_ratio",
            "chirps_precip",
            "precip_lag_3d",
            "precip_lag_7d",
            "days_from_cny",
            "cny_sin",
            "cny_cos",
            "lunar_day",
            "day_of_year",
            "doy_sin",
            "doy_cos",
            "ndvi_imputed_share",
            "ndbi_imputed_share",
            "label_valid",
            "is_full_week",
        ],
    },
}


def _date_column(frame: pd.DataFrame, layer: str) -> str:
    week_column = TABLE_COLUMNS[layer]["week"]
    if week_column in frame.columns:
        return week_column
    for candidate in ("week_start", "week", "observation_date", "date"):
        if candidate in frame.columns:
            return candidate
    raise SystemExit(
        f"CSV has no week column ({week_column}, week_start, observation_date, date)."
    )


def _to_bool(value: object) -> bool | None:
    if value is None or (isinstance(value, float) and pd.isna(value)):
        return None
    if isinstance(value, bool):
        return value
    text = str(value).strip().lower()
    if text in ("true", "1", "yes", "y", "t"):
        return True
    if text in ("false", "0", "no", "n", "f", ""):
        return False
    return None


def prepare_frame(frame: pd.DataFrame, layer: str) -> pd.DataFrame:
    spec = TABLE_COLUMNS[layer]
    date_column = _date_column(frame, layer)
    frame = frame.rename(columns={date_column: spec["week"]})

    missing = [column for column in spec["columns"] if column not in frame.columns]
    if missing:
        raise SystemExit(
            f"{layer} CSV is missing required columns: {', '.join(missing)}"
        )

    frame = frame[spec["columns"]].copy()
    frame[spec["week"]] = pd.to_datetime(frame[spec["week"]], errors="coerce")
    if frame[spec["week"]].isna().any():
        raise SystemExit(f"{spec['week']} contains unparsable dates.")
    not_monday = frame[spec["week"]].dt.weekday != 0
    if not_monday.any():
        raise SystemExit(
            f"{spec['week']} must be Monday-based dates; "
            f"{int(not_monday.sum())} row(s) are not Monday."
        )
    frame[spec["week"]] = frame[spec["week"]].dt.strftime("%Y-%m-%d")

    frame["point_id"] = pd.to_numeric(frame["point_id"], errors="coerce")
    if frame["point_id"].isna().any():
        raise SystemExit("point_id contains missing or non-numeric values.")
    frame["point_id"] = frame["point_id"].astype(int)

    bool_columns = [column for column in ("label_valid", "is_full_week") if column in frame.columns]
    for column in bool_columns:
        parsed = frame[column].map(_to_bool)
        if parsed.isna().any():
            raise SystemExit(f"{column} contains values that are not booleans.")
        frame[column] = parsed.astype(bool)

    text_columns = {"point_id", spec["week"], *bool_columns}
    for column in spec["columns"]:
        if column in text_columns:
            continue
        frame[column] = pd.to_numeric(frame[column], errors="coerce")

    frame = frame.drop_duplicates(subset=["point_id", spec["week"]], keep="last")
    return frame.astype(object).where(pd.notna(frame), None)


def upload(frame: pd.DataFrame, layer: str, batch_size: int = 500) -> int:
    if not settings.has_credentials:
        raise SystemExit(
            "Supabase credentials are not configured. Set SUPABASE_URL and "
            "SUPABASE_SERVICE_ROLE_KEY (or SUPABASE_KEY) in Backend/.env."
        )
    if not settings.supabase_service_role_key:
        print(
            "Warning: SUPABASE_SERVICE_ROLE_KEY is not set; the archive tables "
            "revoke direct access from anon/authenticated, so writes may fail.",
            file=sys.stderr,
        )

    from supabase import create_client

    client = create_client(settings.supabase_url, settings.database_key)
    table = TABLE_COLUMNS[layer]["table"]
    records = frame.to_dict(orient="records")
    written = 0
    for start in range(0, len(records), batch_size):
        batch = records[start : start + batch_size]
        client.table(table).upsert(batch).execute()
        written += len(batch)
        print(f"Upserted {written}/{len(records)} rows into {table}.")
    return written


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--csv", required=True, type=Path, help="Weekly feature CSV.")
    parser.add_argument("--layer", required=True, choices=sorted(TABLE_COLUMNS))
    parser.add_argument(
        "--dry-run",
        action="store_true",
        help="Validate the CSV without writing to Supabase.",
    )
    args = parser.parse_args()

    frame = pd.read_csv(args.csv)
    prepared = prepare_frame(frame, args.layer)
    spec = TABLE_COLUMNS[args.layer]
    print(
        f"{args.layer}: {len(prepared)} rows x {len(prepared.columns)} columns "
        f"ready for {spec['table']} "
        f"(weeks {prepared[spec['week']].min()}..{prepared[spec['week']].max()})."
    )
    if args.dry_run:
        return
    upload(prepared, args.layer)


if __name__ == "__main__":
    main()
