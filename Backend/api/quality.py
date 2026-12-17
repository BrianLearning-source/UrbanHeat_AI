"""Dataset quality and evaluation-period metadata."""

from datetime import date

EVALUATION_START = date(2026, 5, 4)
EVALUATION_END = date(2026, 9, 28)


def evaluation_status(week: date) -> str:
    if EVALUATION_START <= week <= EVALUATION_END:
        return "evaluated_holdout"
    return "outside_evaluated_holdout"
