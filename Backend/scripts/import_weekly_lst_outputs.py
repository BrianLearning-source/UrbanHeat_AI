"""Import weekly v2 LST outputs (per district and per point) into Supabase.

Usage (from the Backend folder):

    python scripts/import_weekly_lst_outputs.py --dir ~/Downloads/app_import_20261012
    python scripts/import_weekly_lst_outputs.py --dir ... --dry-run

Reads SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY (or SUPABASE_KEY) from
Backend/.env through api.config.settings.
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

DISTRICT_TABLE = "weekly_lst_prediction"
POINT_TABLE = "weekly_lst_prediction_point"

DISTRICT_COLUMNS = [
    "kecamatan",
    "week_start",
    "n_points",
    "predicted_lst_c",
    "model_version",
]
POINT_COLUMNS = [
    "point_id",
    "kecamatan",
    "week_start",
    "latitude",
    "longitude",
    "predicted_lst_c",
    "model_version",
]
POINT_OPTIONAL_COLUMNS = ["ndvi", "ndbi"]
DISTRICT_KEYS = ["kecamatan", "week_start"]
POINT_KEYS = ["point_id", "week_start"]


def _load(
    frame: pd.DataFrame,
    columns: list[str],
    keys: list[str],
    optional: list[str] = (),
) -> pd.DataFrame:
    missing = [column for column in columns if column not in frame.columns]
    if missing:
        raise SystemExit(f"CSV is missing columns: {', '.join(missing)}")

    selected = list(columns) + [c for c in optional if c in frame.columns]
    frame = frame[selected].copy()
    frame["week_start"] = pd.to_datetime(frame["week_start"], errors="coerce")
    if frame["week_start"].isna().any():
        raise SystemExit("week_start contains unparsable dates.")
    not_monday = frame["week_start"].dt.day_of_week != 0
    if not_monday.any():
        raise SystemExit(
            f"week_start must be Monday dates; {int(not_monday.sum())} bad row(s)."
        )
    frame["week_start"] = frame["week_start"].dt.strftime("%Y-%m-%d")

    int_columns = [c for c in ("point_id", "n_points") if c in frame.columns]
    for column in int_columns:
        parsed = pd.to_numeric(frame[column], errors="coerce")
        if parsed.isna().any():
            raise SystemExit(f"{column} contains missing/non-numeric values.")
        frame[column] = parsed.astype(int)

    text_columns = {"kecamatan", "week_start", "model_version", *int_columns}
    for column in selected:
        if column in text_columns:
            continue
        frame[column] = pd.to_numeric(frame[column], errors="coerce")

    if frame["predicted_lst_c"].isna().any():
        raise SystemExit("predicted_lst_c contains missing/non-numeric values.")
    if frame["kecamatan"].astype(str).str.strip().eq("").any():
        raise SystemExit("kecamatan contains empty values.")

    frame = frame.drop_duplicates(subset=keys, keep="last")
    return frame.astype(object).where(pd.notna(frame), None)


def import_frame(
    frame: pd.DataFrame,
    table: str,
    columns: list[str],
    keys: list[str],
    batch_size: int = 500,
) -> int:
    if not settings.has_credentials:
        raise SystemExit(
            "Supabase credentials are not configured. Set SUPABASE_URL and "
            "SUPABASE_SERVICE_ROLE_KEY in Backend/.env."
        )

    from supabase import create_client

    client = create_client(settings.supabase_url, settings.database_key)
    records = frame.to_dict(orient="records")
    written = 0
    for start in range(0, len(records), batch_size):
        batch = records[start : start + batch_size]
        client.table(table).upsert(batch, on_conflict=",".join(keys)).execute()
        written += len(batch)
        print(f"Upserted {written}/{len(records)} rows into {table}.")
    return written


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--dir", required=True, type=Path, dest="directory")
    parser.add_argument("--dry-run", action="store_true")
    args = parser.parse_args()

    district_csv = args.directory / "prediksi_per_kecamatan.csv"
    point_csv = args.directory / "prediksi_per_titik.csv"

    district = _load(pd.read_csv(district_csv), DISTRICT_COLUMNS, DISTRICT_KEYS)
    point = _load(
        pd.read_csv(point_csv),
        POINT_COLUMNS,
        POINT_KEYS,
        optional=POINT_OPTIONAL_COLUMNS,
    )

    weeks = sorted(set(district["week_start"]) | set(point["week_start"]))
    print(
        f"district: {len(district)} rows; point: {len(point)} rows; "
        f"weeks: {weeks[0]}..{weeks[-1]} ({len(weeks)})"
    )
    if args.dry_run:
        return
    import_frame(district, DISTRICT_TABLE, DISTRICT_COLUMNS, DISTRICT_KEYS)
    import_frame(point, POINT_TABLE, POINT_COLUMNS, POINT_KEYS)
    print("Done.")


if __name__ == "__main__":
    main()
