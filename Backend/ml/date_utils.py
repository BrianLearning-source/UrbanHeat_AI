"""Date normalization shared by dataset validation and split utilities."""

from __future__ import annotations

from datetime import date, datetime


def parse_observation_date(value: object) -> date | None:
    """Parse an ISO date or timestamp, preserving its stated calendar date."""
    if value is None:
        return None
    text = str(value).strip()
    if not text:
        return None
    try:
        return date.fromisoformat(text)
    except ValueError:
        pass
    try:
        normalized = text[:-1] + "+00:00" if text.endswith("Z") else text
        return datetime.fromisoformat(normalized).date()
    except ValueError:
        return None
