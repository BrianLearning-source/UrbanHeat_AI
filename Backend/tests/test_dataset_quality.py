from datetime import date

import pandas as pd
import pytest

from api.quality import evaluation_status
from api.repositories.supabase import RepositoryError, SupabaseRepository
from api.routes import heatmap


def _repository() -> SupabaseRepository:
    repository = SupabaseRepository.__new__(SupabaseRepository)
    repository._active_dataset_version_id = None
    return repository


def test_active_dataset_version_requires_exactly_one_active_row():
    repository = _repository()
    repository._select_all = lambda *args, **kwargs: [
        {
            "id": "version-1",
            "version_code": "v1",
            "status": "active",
            "grid_count": 116,
        }
    ]

    assert repository.active_dataset_version()["id"] == "version-1"

    repository._select_all = lambda *args, **kwargs: []
    with pytest.raises(RepositoryError, match="found 0"):
        repository.active_dataset_version()

    repository._select_all = lambda *args, **kwargs: [
        {"id": "v1", "status": "active"},
        {"id": "v2", "status": "active"},
    ]
    with pytest.raises(RepositoryError, match="found 2"):
        repository.active_dataset_version()

    repository._select_all = lambda *args, **kwargs: [
        {
            "id": "version-1",
            "version_code": "v1",
            "status": "validated",
            "grid_count": 116,
        }
    ]
    with pytest.raises(RepositoryError, match="is not active"):
        repository.active_dataset_version()


def test_active_dataset_version_explains_validated_and_supports_local_fallback():
    repository = _repository()

    def _only_validated(*args, **kwargs):
        filters = kwargs.get("filters") or {}
        if filters.get("status") == "validated":
            return [
                {
                    "id": "version-val",
                    "version_code": "v1_fixed",
                    "status": "validated",
                    "grid_count": 116,
                }
            ]
        return []

    repository._select_all = _only_validated
    with pytest.raises(RepositoryError, match="validated dataset version"):
        repository.active_dataset_version()

    repository._allow_validated_fallback = True
    selected = repository.active_dataset_version()
    assert selected["id"] == "version-val"
    assert selected["status"] == "validated"


def test_active_grid_rejects_duplicate_point_ids():
    repository = _repository()
    repository.active_dataset_version = lambda: {
        "id": "version-1",
        "version_code": "v1",
        "status": "active",
        "grid_count": 2,
    }
    repository._select_all = lambda *args, **kwargs: [
        {
            "dataset_version_id": "version-1",
            "point_id": 1,
            "latitude": -7.9,
            "longitude": 112.6,
        },
        {
            "dataset_version_id": "version-1",
            "point_id": 1,
            "latitude": -7.9,
            "longitude": 112.6,
        },
    ]

    with pytest.raises(RepositoryError, match="Duplicate point_id"):
        repository.fetch_grid_points()


def test_active_grid_rejects_grid_count_mismatch():
    repository = _repository()
    repository.active_dataset_version = lambda: {
        "id": "version-1",
        "version_code": "v1",
        "status": "active",
        "grid_count": 116,
    }
    repository._select_all = lambda *args, **kwargs: [
        {
            "dataset_version_id": "version-1",
            "point_id": 1,
            "latitude": -7.9,
            "longitude": 112.6,
        }
    ]

    with pytest.raises(RepositoryError, match="grid_count=116"):
        repository.fetch_grid_points()


def test_model_source_rejects_duplicate_point_week_rows():
    repository = _repository()
    repository._select_all = lambda *args, **kwargs: [
        {
            "point_id": 1,
            "week": "2026-09-28",
            "latitude": -7.9,
            "longitude": 112.6,
            "lst_weekly_real": 30.0,
        },
        {
            "point_id": 1,
            "week": "2026-09-28",
            "latitude": -7.9,
            "longitude": 112.6,
            "lst_weekly_real": 30.0,
        },
    ]

    with pytest.raises(RepositoryError, match="Duplicate point_id/week"):
        repository.fetch_model1_rows(
            "2026-09-28",
            ["latitude"],
        )


def test_evaluation_status_distinguishes_holdout_and_latest_week():
    assert evaluation_status(date(2026, 5, 4)) == "evaluated_holdout"
    assert evaluation_status(date(2026, 9, 28)) == "evaluated_holdout"
    assert evaluation_status(date(2026, 10, 5)) == "outside_evaluated_holdout"


def test_available_weeks_exposes_model2_quality_metadata():
    repository = _repository()
    repository.fetch_grid_points = lambda: [
        {"point_id": 1},
        {"point_id": 2},
    ]
    repository._select_all = lambda *args, **kwargs: [
        {
            "point_id": 1,
            "week_start": "2026-10-05",
            "is_full_week": False,
            "label_valid": True,
            "n_real_days": 5,
        },
        {
            "point_id": 2,
            "week_start": "2026-10-05",
            "is_full_week": False,
            "label_valid": True,
            "n_real_days": 6,
        },
    ]

    week = repository.list_weeks("model2")[0]

    assert week["point_count"] == 2
    assert week["is_full_week"] is False
    assert week["label_valid"] is True
    assert week["n_real_days_min"] == 5
    assert week["evaluation_status"] == "outside_evaluated_holdout"


class FakeRepository:
    def active_dataset_version(self):
        return {
            "id": "version-1",
            "version_code": "v1",
            "status": "active",
            "grid_count": 2,
        }

    def fetch_grid_points(self):
        return [
            {
                "dataset_version_id": "version-1",
                "point_id": 1,
                "latitude": -7.9,
                "longitude": 112.6,
            },
            {
                "dataset_version_id": "version-1",
                "point_id": 2,
                "latitude": -7.8,
                "longitude": 112.7,
            },
        ]

    def fetch_model1_rows(self, week, features, point_id=None):
        return pd.DataFrame()

    def fetch_model2_rows(self, week, features, point_id=None):
        return pd.DataFrame(
            [
                {
                    "point_id": 1,
                    "latitude": -7.9,
                    "longitude": 112.6,
                    "is_full_week": False,
                    "label_valid": True,
                    "n_real_days": 5,
                },
                {
                    "point_id": 2,
                    "latitude": -7.8,
                    "longitude": 112.7,
                    "is_full_week": False,
                    "label_valid": True,
                    "n_real_days": 6,
                },
            ]
        )


def test_heatmap_exposes_incomplete_out_of_holdout_quality(monkeypatch):
    monkeypatch.setattr(
        heatmap,
        "predict_layer",
        lambda frame, bundles, name, aqua_share_fallback=None: (
            pd.Series([-1.0, 1.0]),
            [],
        ),
    )
    response = heatmap.get_heatmap(
        week="2026-10-05",
        model="model2",
        repository=FakeRepository(),
        bundles={
            "model1": {"features": []},
            "model2": {"features": ["latitude"]},
        },
    )

    assert response.quality.status == "incomplete"
    assert response.quality.week == date(2026, 10, 5)
    assert response.quality.is_full_week is False
    assert response.quality.label_valid is True
    assert response.quality.evaluation.status == "outside_evaluated_holdout"
    assert response.layers["model2"].incomplete_points == 2
    assert response.layers["model2"].is_full_week is False


def test_heatmap_rejects_orphaned_model_point_ids(monkeypatch):
    repository = FakeRepository()
    repository.fetch_model2_rows = lambda *args, **kwargs: pd.DataFrame(
        [
            {
                "point_id": 99,
                "latitude": -7.9,
                "longitude": 112.6,
                "is_full_week": True,
                "label_valid": True,
                "n_real_days": 7,
            }
        ]
    )
    with pytest.raises(RepositoryError, match="orphaned point_id"):
        heatmap.get_heatmap(
            week="2026-10-05",
            model="model2",
            repository=repository,
            bundles={
                "model1": {"features": []},
                "model2": {"features": ["latitude"]},
            },
        )


def test_heatmap_exposes_invalid_label_quality(monkeypatch):
    repository = FakeRepository()
    repository.fetch_model2_rows = lambda *args, **kwargs: pd.DataFrame(
        [
            {
                "point_id": 1,
                "latitude": -7.9,
                "longitude": 112.6,
                "is_full_week": True,
                "label_valid": False,
                "n_real_days": 1,
            },
            {
                "point_id": 2,
                "latitude": -7.8,
                "longitude": 112.7,
                "is_full_week": True,
                "label_valid": False,
                "n_real_days": 1,
            },
        ]
    )
    monkeypatch.setattr(
        heatmap,
        "predict_layer",
        lambda frame, bundles, name, aqua_share_fallback=None: (
            pd.Series([-1.0, 1.0]),
            [],
        ),
    )

    response = heatmap.get_heatmap(
        week="2026-09-28",
        model="model2",
        repository=repository,
        bundles={
            "model1": {"features": []},
            "model2": {"features": ["latitude"]},
        },
    )

    assert response.quality.status == "invalid_label"
    assert response.quality.label_valid is False
    assert response.layers["model2"].invalid_label_points == 2


@pytest.mark.parametrize(
    ("model", "week_column"),
    [("model1", "week"), ("model2", "week_start")],
)
def test_model_reads_use_week_and_point_order(model, week_column):
    repository = _repository()
    repository.fetch_grid_points = lambda: [{"point_id": 1}]
    orderings = []
    row = {
        "point_id": 1,
        week_column: "2026-09-28",
        "lst_weekly_real": 30.0,
        "is_full_week": True,
        "label_valid": True,
        "n_real_days": 7,
    }

    def _select_all(*args, **kwargs):
        orderings.append(kwargs["order_by"])
        return [row]

    repository._select_all = _select_all
    repository.list_weeks(model)
    if model == "model1":
        repository.fetch_model1_rows("2026-09-28", [])
    else:
        repository.fetch_model2_rows("2026-09-28", [])

    assert orderings == [
        (week_column, "point_id"),
        (week_column, "point_id"),
    ]


def test_select_all_applies_composite_order_to_each_page():
    class _Response:
        def __init__(self, data):
            self.data = data

    class _Query:
        def __init__(self, client):
            self.client = client
            self.order_columns = []
            self.start = 0
            self.end = 0

        def select(self, columns):
            return self

        def order(self, column):
            self.order_columns.append(column)
            return self

        def range(self, start, end):
            self.start = start
            self.end = end
            return self

        def execute(self):
            self.client.requests.append(
                (tuple(self.order_columns), self.start, self.end)
            )
            return _Response(self.client.rows[self.start : self.end + 1])

    class _Client:
        def __init__(self, rows):
            self.rows = rows
            self.requests = []

        def table(self, table):
            return _Query(self)

    rows = [
        {"week": "2026-09-28", "point_id": 1},
        {"week": "2026-09-28", "point_id": 2},
        {"week": "2026-10-05", "point_id": 1},
    ]
    repository = _repository()
    repository._client = _Client(rows)

    result = repository._select_all(
        "urban_heat_ml_weekly_model1_v1_fixed",
        columns="week,point_id",
        order_by=("week", "point_id"),
        page_size=2,
    )

    assert result == rows
    assert repository._client.requests == [
        (("week", "point_id"), 0, 1),
        (("week", "point_id"), 2, 3),
    ]


def test_heatmap_detects_missing_model_point_ids(monkeypatch):
    repository = FakeRepository()
    repository.fetch_model2_rows = lambda *args, **kwargs: pd.DataFrame(
        [
            {
                "point_id": 1,
                "latitude": -7.9,
                "longitude": 112.6,
                "is_full_week": True,
                "label_valid": True,
                "n_real_days": 7,
            }
        ]
    )
    monkeypatch.setattr(
        heatmap,
        "predict_layer",
        lambda frame, bundles, name, aqua_share_fallback=None: (
            pd.Series([-1.0]),
            [],
        ),
    )

    response = heatmap.get_heatmap(
        week="2026-09-28",
        model="model2",
        repository=repository,
        bundles={
            "model1": {"features": []},
            "model2": {"features": ["latitude"]},
        },
    )

    assert response.quality.status == "partial"
    assert response.layers["model2"].available_points == 1
    assert response.layers["model2"].missing_points == 1
