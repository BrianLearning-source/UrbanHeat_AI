"""Read-only validation and reporting for the candidate ML dataset."""

from __future__ import annotations

import argparse
import csv
import hashlib
import math
import statistics
from dataclasses import dataclass
from pathlib import Path

from .date_utils import parse_observation_date


DEFAULT_DATASET = (
    Path(__file__).resolve().parents[2]
    / "ML2"
    / "malang_urbanheat_dataset_with_road_density_1year.csv"
)
DEFAULT_REPORT = Path(__file__).resolve().parent / "reports" / "dataset_validation.md"
SUSPICIOUS_THRESHOLD = 10.0
REQUIRED_COLUMNS = (
    "point_id",
    "observation_date",
    "latitude",
    "longitude",
    "lst_celsius",
)


@dataclass(frozen=True)
class SuspiciousObservation:
    row_number: int
    point_id: str
    observation_date: str
    latitude: str
    longitude: str
    target_value: float


@dataclass(frozen=True)
class DatasetValidation:
    dataset_path: Path
    sha256: str
    columns: tuple[str, ...]
    row_count: int
    date_min: str | None
    date_max: str | None
    distinct_dates: int
    distinct_locations: int
    duplicate_key_count: int
    duplicate_examples: tuple[tuple[str, str], ...]
    missing_point_id_count: int
    missing_observation_date_count: int
    invalid_date_count: int
    invalid_date_examples: tuple[tuple[int, str, str], ...]
    missing_coordinate_count: int
    invalid_coordinate_count: int
    coordinate_issue_examples: tuple[tuple[int, str, str, str], ...]
    suspicious_threshold: float
    missing_or_invalid_target_count: int
    suspicious_observations: tuple[SuspiciousObservation, ...]
    target_min: float | None
    target_q01: float | None
    target_median: float | None
    target_q99: float | None
    target_max: float | None
    target_mean: float | None


def inspect_dataset(
    dataset_path: Path = DEFAULT_DATASET,
    *,
    threshold: float = SUSPICIOUS_THRESHOLD,
) -> DatasetValidation:
    """Inspect all rows and retain suspicious target values in the result."""
    if not math.isfinite(threshold):
        raise ValueError("Suspicious-value threshold must be finite.")
    path = dataset_path.resolve()
    digest = hashlib.sha256(path.read_bytes()).hexdigest()
    with path.open("r", encoding="utf-8-sig", newline="") as stream:
        reader = csv.DictReader(stream)
        columns = tuple(reader.fieldnames or ())
        missing_columns = [column for column in REQUIRED_COLUMNS if column not in columns]
        if missing_columns:
            raise ValueError(f"Dataset is missing required columns: {missing_columns}")
        rows = list(reader)

    dates = []
    locations: set[tuple[float, float]] = set()
    keys: dict[tuple[str, str], int] = {}
    duplicate_examples: list[tuple[str, str]] = []
    missing_point_id_count = 0
    missing_observation_date_count = 0
    invalid_date_count = 0
    invalid_date_examples: list[tuple[int, str, str]] = []
    missing_coordinate_count = 0
    invalid_coordinate_count = 0
    coordinate_issue_examples: list[tuple[int, str, str, str]] = []
    targets: list[float] = []
    suspicious: list[SuspiciousObservation] = []
    missing_or_invalid_target_count = 0

    for row_number, row in enumerate(rows, start=2):
        point_id = _text(row.get("point_id"))
        observation_date = _text(row.get("observation_date"))
        parsed_date = parse_observation_date(observation_date)
        if not point_id:
            missing_point_id_count += 1
        if not observation_date:
            missing_observation_date_count += 1
        elif parsed_date is None:
            invalid_date_count += 1
            if len(invalid_date_examples) < 10:
                invalid_date_examples.append(
                    (row_number, point_id, observation_date)
                )
        else:
            dates.append(parsed_date)

        if point_id and parsed_date is not None:
            key = (point_id, parsed_date.isoformat())
            if key in keys:
                if key not in duplicate_examples and len(duplicate_examples) < 5:
                    duplicate_examples.append(key)
                keys[key] += 1
            else:
                keys[key] = 1

        latitude_text = _text(row.get("latitude"))
        longitude_text = _text(row.get("longitude"))
        missing_coordinate = not latitude_text or not longitude_text
        if missing_coordinate:
            missing_coordinate_count += 1
        latitude = _finite_coordinate(latitude_text, -90.0, 90.0)
        longitude = _finite_coordinate(longitude_text, -180.0, 180.0)
        invalid_coordinate = (
            (bool(latitude_text) and latitude is None)
            or (bool(longitude_text) and longitude is None)
        )
        if invalid_coordinate:
            invalid_coordinate_count += 1
        if (
            not missing_coordinate
            and not invalid_coordinate
            and latitude is not None
            and longitude is not None
        ):
            locations.add((latitude, longitude))
        if (missing_coordinate or invalid_coordinate) and len(coordinate_issue_examples) < 10:
            coordinate_issue_examples.append(
                (
                    row_number,
                    latitude_text,
                    longitude_text,
                    "missing and/or invalid or out of range",
                )
            )

        try:
            target_value = float(row.get("lst_celsius"))
        except (TypeError, ValueError):
            target_value = math.nan
        if not math.isfinite(target_value):
            missing_or_invalid_target_count += 1
            continue
        targets.append(target_value)
        if target_value < threshold:
            suspicious.append(
                SuspiciousObservation(
                    row_number=row_number,
                    point_id=point_id,
                    observation_date=observation_date,
                    latitude=latitude_text,
                    longitude=longitude_text,
                    target_value=target_value,
                )
            )

    sorted_targets = sorted(targets)
    return DatasetValidation(
        dataset_path=path,
        sha256=digest,
        columns=columns,
        row_count=len(rows),
        date_min=min(dates).isoformat() if dates else None,
        date_max=max(dates).isoformat() if dates else None,
        distinct_dates=len(set(dates)),
        distinct_locations=len(locations),
        duplicate_key_count=sum(count - 1 for count in keys.values() if count > 1),
        duplicate_examples=tuple(duplicate_examples),
        missing_point_id_count=missing_point_id_count,
        missing_observation_date_count=missing_observation_date_count,
        invalid_date_count=invalid_date_count,
        invalid_date_examples=tuple(invalid_date_examples),
        missing_coordinate_count=missing_coordinate_count,
        invalid_coordinate_count=invalid_coordinate_count,
        coordinate_issue_examples=tuple(coordinate_issue_examples),
        suspicious_threshold=threshold,
        missing_or_invalid_target_count=missing_or_invalid_target_count,
        suspicious_observations=tuple(suspicious),
        target_min=sorted_targets[0] if sorted_targets else None,
        target_q01=_percentile(sorted_targets, 0.01),
        target_median=statistics.median(sorted_targets) if sorted_targets else None,
        target_q99=_percentile(sorted_targets, 0.99),
        target_max=sorted_targets[-1] if sorted_targets else None,
        target_mean=statistics.fmean(sorted_targets) if sorted_targets else None,
    )


def render_markdown(report: DatasetValidation) -> str:
    """Render a report that distinguishes measured file facts from provenance."""
    lines = [
        "# Candidate ML Dataset Validation Report",
        "",
        "**Status:** Read-only structural/range report; no records were changed or filtered.",
        "**Target unit:** UNKNOWN. `lst_celsius` is a column label, not verified unit evidence.",
        "**Source provenance / QA:** UNKNOWN for these rows; this report does not assign provider identity or quality status.",
        "",
        "## Dataset identity",
        "",
        f"- File: `{report.dataset_path}`",
        f"- SHA-256: `{report.sha256}`",
        f"- Rows: {report.row_count}",
        f"- Columns: {', '.join(f'`{column}`' for column in report.columns)}",
        f"- Date coverage: {report.date_min} through {report.date_max} "
        f"({report.distinct_dates} distinct parsed dates)",
        f"- Distinct coordinate pairs: {report.distinct_locations}",
        f"- Duplicate `(point_id, observation_date)` keys: {report.duplicate_key_count}",
        f"- Duplicate key examples: {report.duplicate_examples or 'None'}",
        f"- Missing point IDs: {report.missing_point_id_count}",
        f"- Missing observation dates: {report.missing_observation_date_count}",
        f"- Invalid observation dates: {report.invalid_date_count}",
        f"- Invalid date examples (CSV row, point_id, raw date): "
        f"{report.invalid_date_examples or 'None'}",
        f"- Rows with missing coordinates: {report.missing_coordinate_count}",
        f"- Rows with invalid/non-finite/out-of-range coordinates: {report.invalid_coordinate_count}",
        f"- Coordinate issue examples (CSV row, latitude, longitude, issue): "
        f"{report.coordinate_issue_examples or 'None'}",
        "- Duplicate dates are normalized to their stated ISO calendar date before key comparison.",
        f"- Missing or non-finite target values: {report.missing_or_invalid_target_count}",
        "",
        "## Target distribution",
        "",
        "These values summarize the numeric `lst_celsius` field as stored; no Celsius",
        "interpretation or scientific validity is implied.",
        "",
        "| Statistic | Stored numeric value |",
        "|---|---:|",
        f"| Minimum | {_fmt(report.target_min)} |",
        f"| 1st percentile (linear interpolation) | {_fmt(report.target_q01)} |",
        f"| Median | {_fmt(report.target_median)} |",
        f"| Mean | {_fmt(report.target_mean)} |",
        f"| 99th percentile (linear interpolation) | {_fmt(report.target_q99)} |",
        f"| Maximum | {_fmt(report.target_max)} |",
        "",
        f"## Values below {report.suspicious_threshold:g} (review flag only)",
        "",
        f"Found **{len(report.suspicious_observations)}** records below the review threshold. "
        "All remain present in the source dataset. The threshold is a screening flag, "
        "not a QA rule; no value is deleted, corrected, or classified as erroneous here.",
        "",
        "| CSV row | `point_id` | `observation_date` | Latitude | Longitude | Stored target value |",
        "|---:|---:|---|---:|---:|---:|",
    ]
    lines.extend(
        f"| {item.row_number} | {_markdown_cell(item.point_id)} | "
        f"{_markdown_cell(item.observation_date)} | {_markdown_cell(item.latitude)} | "
        f"{_markdown_cell(item.longitude)} | {item.target_value:.15g} |"
        for item in report.suspicious_observations
    )
    if not report.suspicious_observations:
        lines.append("| — | — | — | — | — | — |")
    lines.extend(
        [
            "",
            "## Interpretation and next gate",
            "",
            "- **VERIFIED:** row values, keys, dates, and checksum describe this local CSV snapshot only.",
            "- **UNKNOWN:** whether the stored target values are physically valid LST or in Celsius; original product lineage, raw values, QA flags, and processing evidence are not present in this file.",
            "- The six low values must remain in the dataset unless the ML/data owner supplies a documented, predeclared eligibility rule and source evidence. Report sensitivity to any later exclusion rather than silently filtering.",
            "- This report does not authorize or perform model training.",
            "",
        ]
    )
    return "\n".join(lines)


def write_report(
    dataset_path: Path = DEFAULT_DATASET,
    report_path: Path = DEFAULT_REPORT,
) -> DatasetValidation:
    report = inspect_dataset(dataset_path)
    report_path.parent.mkdir(parents=True, exist_ok=True)
    report_path.write_text(render_markdown(report), encoding="utf-8")
    return report


def _percentile(values: list[float], quantile: float) -> float | None:
    if not values:
        return None
    position = (len(values) - 1) * quantile
    lower = math.floor(position)
    upper = math.ceil(position)
    fraction = position - lower
    return values[lower] * (1.0 - fraction) + values[upper] * fraction


def _fmt(value: float | None) -> str:
    return "UNKNOWN" if value is None else f"{value:.6f}"


def _text(value: object) -> str:
    return "" if value is None else str(value).strip()


def _finite_coordinate(value: str, lower: float, upper: float) -> float | None:
    try:
        coordinate = float(value)
    except ValueError:
        return None
    if not math.isfinite(coordinate) or not lower <= coordinate <= upper:
        return None
    return coordinate


def _markdown_cell(value: str) -> str:
    return value.replace("|", r"\|").replace("\r", " ").replace("\n", " ")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--dataset", type=Path, default=DEFAULT_DATASET)
    parser.add_argument("--output", type=Path, default=DEFAULT_REPORT)
    args = parser.parse_args()
    report = write_report(args.dataset, args.output)
    print(f"Dataset rows: {report.row_count}")
    print(f"Duplicate point/date keys: {report.duplicate_key_count}")
    print(f"Low-value review rows: {len(report.suspicious_observations)}")
    print(f"SHA-256: {report.sha256}")
    print(f"Report: {args.output.resolve()}")


if __name__ == "__main__":
    main()
