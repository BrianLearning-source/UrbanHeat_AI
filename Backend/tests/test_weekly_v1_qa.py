"""QA tests for the weekly Model 1 v1 + SHAP integration.

These tests are offline. The API is exercised through FastAPI's TestClient with
an in-memory repository double and deterministic model bundles. The SHAP tests
fit a small synthetic ExtraTreesRegressor inside the test; they do not load the
production joblib artifacts.
"""

from __future__ import annotations

from datetime import date
import math

from fastapi.testclient import TestClient
import numpy as np
import pandas as pd
import pytest
from sklearn.ensemble import ExtraTreesRegressor

from api.app import app
from api.dependencies import get_model_bundles, get_repository
from api.models_loader import explain_model1, weekly_feature_frame
from api.quality import EVALUATION_END, EVALUATION_START, evaluation_status
from api.repositories.supabase import (
    MODEL1_TABLE,
    MODEL2_TABLE,
    RepositoryError,
)

MODEL1_FEATURES = [
    "latitude",
    "longitude",
    "ndvi",
    "ndbi",
    "aqua_share",
    "doy_sin",
    "doy_cos",
]
MODEL2_FEATURES = ["ndvi", "ndbi"]

ARCHIVE_WEEK = "2026-11-02"
WEEKLY_WEEK = "2026-12-21"
EMPTY_WEEK = "2026-12-28"
MODEL1_VERSION = "urbanheat_extratrees_lst_v1_fixed"
MODEL2_VERSION = "urbanheat_spatial_anomaly_hgb_v1_fixed"

POINTS = [
    {"point_id": 101, "latitude": -7.90, "longitude": 112.60},
    {"point_id": 102, "latitude": -7.95, "longitude": 112.63},
    {"point_id": 103, "latitude": -7.98, "longitude": 112.66},
]

POINT_FEATURES = {
    101: {
        "latitude": -7.90,
        "longitude": 112.60,
        "ndvi": 0.15,
        "ndbi": 0.10,
        "aqua_share": 0.40,
        "doy_sin": -0.80,
        "doy_cos": 0.60,
    },
    102: {
        "latitude": -7.95,
        "longitude": 112.63,
        "ndvi": 0.30,
        "ndbi": 0.05,
        "aqua_share": 0.50,
        "doy_sin": -0.70,
        "doy_cos": 0.70,
    },
    103: {
        "latitude": -7.98,
        "longitude": 112.66,
        "ndvi": 0.45,
        "ndbi": -0.01,
        "aqua_share": 0.45,
        "doy_sin": -0.60,
        "doy_cos": 0.80,
    },
}
POINT_OBSERVED_LST = {101: 31.0, 102: 29.5, 103: 28.0}

# Weekly-point rows are deliberately different from the archive values so tests
# can prove the route computes Model 1 v1 from ndvi/ndbi and does not silently
# return the stored `predicted_lst_c` column.
WEEKLY_POINT_ROWS = {
    101: {"ndvi": 0.20, "ndbi": 0.08, "aqua_share": 0.45, "stored": 30.0},
    102: {"ndvi": 0.30, "ndbi": 0.05, "aqua_share": 0.45, "stored": 30.5},
    103: {"ndvi": 0.40, "ndbi": 0.00, "aqua_share": 0.45, "stored": 31.0},
}

# Expected outputs for the deterministic formula estimators and offset 0.5.
# Model 1: 30 + 20 * ndvi + 2 * ndbi - offset
# Model 2: -0.5 + 5 * ndbi
ARCHIVE_EXPECTED_LST = {101: 32.7, 102: 35.6, 103: 38.48}
ARCHIVE_EXPECTED_ANOMALY = {101: 0.0, 102: -0.25, 103: -0.55}
WEEKLY_EXPECTED_LST = {101: 33.66, 102: 35.6, 103: 37.5}


class FormulaEstimator:
    """Small deterministic estimator for offline API tests."""

    def __init__(self, formula) -> None:
        self._formula = formula

    def predict(self, frame: pd.DataFrame) -> np.ndarray:
        values = self._formula(frame)
        return np.asarray(values, dtype=float).reshape(-1)


def _fake_bundles() -> dict[str, dict]:
    return {
        "model1": {
            "model": FormulaEstimator(
                lambda frame: 30.0
                + frame["ndvi"].to_numpy(dtype=float) * 20.0
                + frame["ndbi"].to_numpy(dtype=float) * 2.0
            ),
            "offset_c": 0.5,
            "features": list(MODEL1_FEATURES),
            "model_version": MODEL1_VERSION,
            "target": "lst_weekly_real",
        },
        "model2": {
            "model": FormulaEstimator(
                lambda frame: -0.5
                + frame["ndbi"].to_numpy(dtype=float) * 5.0
            ),
            "features": list(MODEL2_FEATURES),
            "model_version": MODEL2_VERSION,
            "target": "spatial_anomaly_c",
        },
    }


def _shap_bundles() -> tuple[dict[str, dict], pd.DataFrame]:
    """Return bundles with a real, tiny ExtraTreesRegressor for SHAP tests."""
    rng = np.random.default_rng(11)
    n_rows = 80
    frame = pd.DataFrame(
        {feature: rng.normal(0.0, 0.5, n_rows) for feature in MODEL1_FEATURES}
    )
    target = (
        30.0
        + frame["ndvi"].to_numpy() * 4.0
        + frame["ndbi"].to_numpy() * 2.0
        + rng.normal(0.0, 0.02, n_rows)
    )
    model = ExtraTreesRegressor(n_estimators=8, random_state=7)
    model.fit(frame[MODEL1_FEATURES], target)
    bundles = _fake_bundles()
    bundles["model1"] = {
        "model": model,
        "offset_c": 0.5631954905374161,
        "features": list(MODEL1_FEATURES),
        "model_version": MODEL1_VERSION,
        "target": "lst_weekly_real",
    }
    return bundles, frame


class FakeWeeklyRepository:
    """In-memory repository covering archive rows and weekly-point fallback."""

    def __init__(
        self,
        *,
        version_error: bool = False,
        archive_weeks: tuple[str, ...] = (ARCHIVE_WEEK,),
        weekly_point_weeks: tuple[str, ...] = (WEEKLY_WEEK,),
        district_rows: list[dict] | None = None,
        district_weeks: list[str] | None = None,
    ) -> None:
        self.version_error = version_error
        self.archive_weeks = set(archive_weeks)
        self.weekly_point_weeks = set(weekly_point_weeks)
        self._district_rows = district_rows
        self._district_weeks = district_weeks

    def active_dataset_version(self) -> dict[str, object]:
        if self.version_error:
            raise RepositoryError(
                "Dataset-version selection is ambiguous or unavailable: "
                "expected exactly one active dataset version, found 0."
            )
        return {
            "id": "version-1",
            "version_code": "training_v3_test",
            "status": "active",
            "grid_count": len(POINTS),
        }

    def fetch_grid_points(self) -> list[dict]:
        return [dict(point) for point in POINTS]

    def fetch_point(self, point_id: int) -> dict | None:
        point = next(
            (item for item in POINTS if item["point_id"] == point_id), None
        )
        if point is None:
            return None
        return {
            **point,
            "landcover_class": "urban_builtup",
            "builtup_pct": 60.0,
        }

    def list_weeks(self, model: str, point_id: int | None = None) -> list[dict]:
        if model != "model1":
            return []
        rows = []
        for week in sorted(self.archive_weeks):
            parsed = date.fromisoformat(week)
            rows.append(
                {
                    "week": parsed,
                    "point_count": len(POINTS),
                    "source": MODEL1_TABLE,
                    "complete_points": len(POINTS),
                    "incomplete_points": 0,
                    "valid_label_points": len(POINTS),
                    "invalid_label_points": 0,
                    "is_full_week": True,
                    "label_valid": True,
                    "n_real_days_min": 7,
                    "evaluation_status": evaluation_status(parsed),
                    "evaluation_period_start": EVALUATION_START,
                    "evaluation_period_end": EVALUATION_END,
                }
            )
        return rows

    def list_weekly_lst_point_weeks(self) -> list[date]:
        return [
            date.fromisoformat(week) for week in sorted(self.weekly_point_weeks)
        ]

    def fetch_model1_rows(
        self, week: str, features: list[str], point_id: int | None = None
    ) -> pd.DataFrame:
        if week not in self.archive_weeks:
            return pd.DataFrame()
        rows = []
        for point in POINTS:
            pid = point["point_id"]
            if point_id is not None and pid != point_id:
                continue
            source = POINT_FEATURES[pid]
            row: dict[str, object] = {"point_id": pid}
            for feature in features:
                row[feature] = source.get(feature)
            row["lst_weekly_real"] = POINT_OBSERVED_LST[pid]
            rows.append(row)
        return pd.DataFrame(rows)

    def fetch_model2_rows(
        self, week: str, features: list[str], point_id: int | None = None
    ) -> pd.DataFrame:
        if week not in self.archive_weeks:
            return pd.DataFrame()
        rows = []
        for point in POINTS:
            pid = point["point_id"]
            if point_id is not None and pid != point_id:
                continue
            source = POINT_FEATURES[pid]
            row: dict[str, object] = {"point_id": pid}
            for feature in features:
                row[feature] = source.get(feature)
            row.update(
                {"is_full_week": True, "label_valid": True, "n_real_days": 7}
            )
            rows.append(row)
        return pd.DataFrame(rows)

    def fetch_weekly_lst_points(
        self, week: str, point_id: int | None = None
    ) -> list[dict]:
        if week not in self.weekly_point_weeks:
            return []
        rows = []
        for point in POINTS:
            pid = point["point_id"]
            if point_id is not None and pid != point_id:
                continue
            values = WEEKLY_POINT_ROWS[pid]
            rows.append(
                {
                    "point_id": pid,
                    "latitude": point["latitude"],
                    "longitude": point["longitude"],
                    "predicted_lst_c": values["stored"],
                    "model_version": MODEL1_VERSION,
                    "ndvi": values["ndvi"],
                    "ndbi": values["ndbi"],
                    "aqua_share": values["aqua_share"],
                }
            )
        return rows

    def fetch_weekly_lst(self, week: str | None) -> list[dict]:
        if self._district_rows is not None:
            if week is None or week == WEEKLY_WEEK:
                return [dict(row) for row in self._district_rows]
            return []
        if week is None or week == WEEKLY_WEEK:
            return _default_district_rows()
        return []

    def list_weekly_lst_weeks(self) -> list[str]:
        if self._district_weeks is not None:
            return list(self._district_weeks)
        return ["2026-12-14", WEEKLY_WEEK, "not-a-date"]


def _default_district_rows() -> list[dict]:
    return [
        {
            "kecamatan": "Klojen",
            "week_start": WEEKLY_WEEK,
            "n_points": 7,
            "predicted_lst_c": 31.696,
            "model_version": MODEL1_VERSION,
        },
        {
            "kecamatan": "Blimbing",
            "week_start": WEEKLY_WEEK,
            "n_points": 16,
            "predicted_lst_c": 31.550,
            "model_version": MODEL1_VERSION,
        },
        {
            "kecamatan": "Sukun",
            "week_start": WEEKLY_WEEK,
            "n_points": 25,
            "predicted_lst_c": 30.556,
            "model_version": "",
        },
        {
            "kecamatan": "",
            "week_start": WEEKLY_WEEK,
            "n_points": 1,
            "predicted_lst_c": 99.0,
            "model_version": "junk",
        },
        {
            "kecamatan": "Klojen",
            "week_start": "not-a-date",
            "n_points": 1,
            "predicted_lst_c": 99.0,
            "model_version": "junk",
        },
    ]


@pytest.fixture
def client_factory():
    def _make(
        repository: FakeWeeklyRepository,
        bundles: dict[str, dict] | None = None,
    ) -> TestClient:
        app.dependency_overrides[get_repository] = lambda: repository
        app.dependency_overrides[get_model_bundles] = lambda: (
            bundles or _fake_bundles()
        )
        return TestClient(app)

    yield _make
    app.dependency_overrides.clear()


# ---------------------------------------------------------------------------
# Feature-frame and SHAP unit tests
# ---------------------------------------------------------------------------


def test_weekly_feature_frame_builds_all_model1_features_and_calendar_terms():
    doy = date.fromisoformat(ARCHIVE_WEEK).timetuple().tm_yday
    frame, notes = weekly_feature_frame(
        {
            "latitude": -7.95,
            "longitude": 112.63,
            "ndvi": 0.30,
            "ndbi": 0.05,
            "aqua_share": 0.42,
        },
        ARCHIVE_WEEK,
    )

    assert frame is not None
    assert notes == []
    assert list(frame.columns) == MODEL1_FEATURES
    row = frame.iloc[0]
    assert row["latitude"] == pytest.approx(-7.95)
    assert row["longitude"] == pytest.approx(112.63)
    assert row["ndvi"] == pytest.approx(0.30)
    assert row["ndbi"] == pytest.approx(0.05)
    assert row["aqua_share"] == pytest.approx(0.42)
    assert row["doy_sin"] == pytest.approx(math.sin(2 * math.pi * doy / 365.25))
    assert row["doy_cos"] == pytest.approx(math.cos(2 * math.pi * doy / 365.25))


def test_weekly_feature_frame_uses_documented_aqua_share_default():
    frame, _ = weekly_feature_frame(
        {
            "latitude": -7.95,
            "longitude": 112.63,
            "ndvi": 0.30,
            "ndbi": 0.05,
        },
        ARCHIVE_WEEK,
    )

    assert frame is not None
    assert frame.iloc[0]["aqua_share"] == pytest.approx(0.45)


def test_weekly_feature_frame_explains_missing_features_and_bad_week():
    missing, notes = weekly_feature_frame(
        {"latitude": -7.95, "longitude": 112.63, "ndbi": 0.05},
        ARCHIVE_WEEK,
    )
    assert missing is None
    assert notes == ["ndvi/ndbi features are not stored for this row."]

    bad_week, bad_notes = weekly_feature_frame(
        {
            "latitude": -7.95,
            "longitude": 112.63,
            "ndvi": 0.30,
            "ndbi": 0.05,
        },
        "not-a-week",
    )
    assert bad_week is None
    assert bad_notes == ["invalid week_start."]


def test_explain_model1_shap_is_additive_and_offset_adjusted():
    bundles, train_frame = _shap_bundles()
    bundle = bundles["model1"]
    sample = train_frame[MODEL1_FEATURES].iloc[[0]].copy()

    factors, base, notes = explain_model1(sample, bundles)

    assert base is not None
    assert len(factors) == len(MODEL1_FEATURES)
    assert {factor["feature"] for factor in factors} == set(MODEL1_FEATURES)
    assert sum(factor["percentage"] for factor in factors) == 100
    percentages = [factor["percentage"] for factor in factors]
    assert percentages == sorted(percentages, reverse=True)
    assert all(
        factor["direction"] in ("increase", "decrease") for factor in factors
    )
    assert all(
        factor["impact_label"].endswith("% impact") for factor in factors
    )
    assert any(
        "attributions, not causal effects" in note for note in notes
    )

    raw_prediction = float(
        bundle["model"].predict(sample[MODEL1_FEATURES])[0]
    ) - float(bundle["offset_c"])
    reconstructed = base + sum(
        factor["contribution_celsius"] for factor in factors
    )
    assert reconstructed == pytest.approx(raw_prediction, abs=0.001)


# ---------------------------------------------------------------------------
# /weeks/available
# ---------------------------------------------------------------------------


def test_available_weeks_unions_archive_and_weekly_point_weeks(
    client_factory,
):
    client = client_factory(FakeWeeklyRepository())

    response = client.get("/weeks/available?model=both")

    assert response.status_code == 200
    body = response.json()
    assert body["shared_weeks"] == [ARCHIVE_WEEK, WEEKLY_WEEK]
    assert [row["week"] for row in body["weeks"]["model1"]] == [ARCHIVE_WEEK]
    assert body["weeks"]["model2"] == []
    assert any(
        "weekly point predictions (Model 1); Model 2 is not required" in note
        for note in body["notes"]
    )


def test_available_weeks_model1_only_has_no_shared_weeks(client_factory):
    client = client_factory(FakeWeeklyRepository())

    response = client.get("/weeks/available?model=model1")

    assert response.status_code == 200
    body = response.json()
    assert body["requested_model"] == "model1"
    assert body["shared_weeks"] is None
    assert list(body["weeks"]) == ["model1"]
    assert body["notes"] == [
        "model1: week from its own source table"
    ]


# ---------------------------------------------------------------------------
# /heatmap
# ---------------------------------------------------------------------------


def test_heatmap_uses_model1_archive_as_primary_source(client_factory):
    client = client_factory(FakeWeeklyRepository())

    response = client.get(
        f"/heatmap?week={ARCHIVE_WEEK}&model=both"
    )

    assert response.status_code == 200
    body = response.json()
    assert body["returned_points"] == len(POINTS)
    assert body["layers"]["model1"]["source_table"] == MODEL1_TABLE
    assert body["layers"]["model1"]["available_points"] == len(POINTS)
    assert body["layers"]["model2"]["source_table"] == MODEL2_TABLE
    assert body["layers"]["model2"]["available_points"] == len(POINTS)
    assert body["quality"]["status"] == "complete"
    assert body["model1_calibration"]["status"] == "uncalibrated"
    assert body["model1_calibration"]["applied"] is False
    assert body["dataset_version"]["version_code"] == "training_v3_test"

    points = {point["point_id"]: point for point in body["points"]}
    for pid, point in points.items():
        assert point["lst_status"] == "available"
        assert point["anomaly_status"] == "available"
        assert point["predicted_lst_c"] == pytest.approx(
            ARCHIVE_EXPECTED_LST[pid]
        )
        assert point["predicted_anomaly_c"] == pytest.approx(
            ARCHIVE_EXPECTED_ANOMALY[pid]
        )
        assert point["observed_lst_c"] == pytest.approx(
            POINT_OBSERVED_LST[pid]
        )
        assert point["lst_calibration_status"] == "uncalibrated"
        assert point["is_full_week"] is True
        assert point["label_valid"] is True
        assert point["n_real_days"] == 7


def test_heatmap_falls_back_to_weekly_point_source_when_archive_is_empty(
    client_factory,
):
    client = client_factory(FakeWeeklyRepository())

    response = client.get(f"/heatmap?week={WEEKLY_WEEK}&model=both")

    assert response.status_code == 200
    body = response.json()
    assert body["returned_points"] == len(POINTS)
    assert (
        body["layers"]["model1"]["source_table"]
        == "weekly_lst_prediction_point"
    )
    assert body["layers"]["model1"]["available_points"] == len(POINTS)
    assert body["layers"]["model2"]["source_table"] == (
        "weekly_lst_prediction_point"
    )
    assert body["layers"]["model2"]["available_points"] == 0
    assert body["model_versions"] == [MODEL1_VERSION]
    assert body["quality"]["status"] == "complete"
    assert body["model1_calibration"]["status"] == "uncalibrated"
    assert any(
        "weekly_lst_prediction_point" in warning
        for warning in body["warnings"]
    )

    points = {point["point_id"]: point for point in body["points"]}
    for pid, point in points.items():
        assert point["lst_status"] == "available"
        assert point["anomaly_status"] == "not_available"
        assert point["predicted_anomaly_c"] is None
        assert point["predicted_lst_c"] == pytest.approx(
            WEEKLY_EXPECTED_LST[pid]
        )
        # Stored weekly values differ; the computed Model 1 v1 value must win.
        assert point["predicted_lst_c"] != pytest.approx(
            WEEKLY_POINT_ROWS[pid]["stored"]
        )


def test_heatmap_and_hotspots_validate_the_monday_week(client_factory):
    client = client_factory(FakeWeeklyRepository())

    invalid_day = client.get("/heatmap?week=2026-11-03")
    assert invalid_day.status_code == 422
    assert "Monday" in invalid_day.json()["detail"]

    bad_format = client.get("/heatmap?week=not-a-date")
    assert bad_format.status_code == 422
    assert "ISO date" in bad_format.json()["detail"]

    hotspots_invalid = client.get("/hotspots?week=2026-11-03")
    assert hotspots_invalid.status_code == 422


def test_data_endpoints_return_503_when_no_active_dataset_version(
    client_factory,
):
    client = client_factory(FakeWeeklyRepository(version_error=True))

    heatmap_response = client.get(
        f"/heatmap?week={ARCHIVE_WEEK}&model=both"
    )
    predict_response = client.post(
        "/predict", json={"point_id": 101, "week_start": ARCHIVE_WEEK}
    )
    mitigations_response = client.get(
        f"/mitigations?point_id=101&week={ARCHIVE_WEEK}"
    )

    for response in (
        heatmap_response,
        predict_response,
        mitigations_response,
    ):
        assert response.status_code == 503
        assert "expected exactly one active dataset version" in (
            response.json()["detail"]
        )


# ---------------------------------------------------------------------------
# /predict
# ---------------------------------------------------------------------------


def test_predict_returns_shap_factors_and_never_persists(client_factory):
    bundles, sample = _shap_bundles()
    client = client_factory(FakeWeeklyRepository(), bundles)

    response = client.post(
        "/predict",
        json={"point_id": 102, "week_start": ARCHIVE_WEEK},
    )

    assert response.status_code == 200
    body = response.json()
    assert body["prediction_persisted"] is False
    assert body["model1"]["status"] == "available"
    assert body["model1"]["source_table"] == MODEL1_TABLE
    assert body["model1"]["model_version"] == MODEL1_VERSION
    assert body["model1"]["calibration"]["status"] == "uncalibrated"
    assert body["model1"]["calibration"]["applied"] is False

    factors = body["model1"]["shap_factors"]
    assert len(factors) == len(MODEL1_FEATURES)
    assert {factor["feature"] for factor in factors} == set(MODEL1_FEATURES)
    assert sum(factor["percentage"] for factor in factors) == 100
    assert any(
        "attributions, not causal effects" in note
        for note in body["model1"]["shap_notes"]
    )
    reconstructed = body["model1"]["shap_base_value_c"] + sum(
        factor["contribution_celsius"] for factor in factors
    )
    assert reconstructed == pytest.approx(
        body["model1"]["value_c"], abs=0.001
    )

    assert body["model2"]["status"] == "available"
    assert body["model2"]["source_table"] == MODEL2_TABLE
    assert body["model2"]["calibration"] is None
    assert any(
        "separate layers" in warning for warning in body["warnings"]
    )
    assert body["dataset_version"]["version_code"] == "training_v3_test"
    assert body["quality"]["status"] == "complete"


def test_predict_falls_back_to_weekly_point_source(client_factory):
    client = client_factory(FakeWeeklyRepository())

    response = client.post(
        "/predict",
        json={"point_id": 102, "week_start": WEEKLY_WEEK},
    )

    assert response.status_code == 200
    body = response.json()
    assert body["prediction_persisted"] is False
    assert body["model1"]["status"] == "available"
    assert body["model1"]["source_table"] == "weekly_lst_prediction_point"
    assert body["model1"]["model_version"] == MODEL1_VERSION
    assert body["model1"]["value_c"] == pytest.approx(
        WEEKLY_EXPECTED_LST[102]
    )
    assert body["model1"]["value_c"] != pytest.approx(
        WEEKLY_POINT_ROWS[102]["stored"]
    )
    assert body["model1"]["shap_factors"] == []
    assert body["model1"]["shap_base_value_c"] is None
    assert body["model1"]["shap_notes"]

    assert body["model2"]["status"] == "not_available"
    assert body["model2"]["value_c"] is None
    assert any(
        "weekly_lst_prediction_point" in warning
        for warning in body["warnings"]
    )


def test_predict_validates_point_id_and_monday_week(client_factory):
    client = client_factory(FakeWeeklyRepository())

    tuesday = client.post(
        "/predict",
        json={"point_id": 102, "week_start": "2026-11-03"},
    )
    assert tuesday.status_code == 422
    assert "Monday" in str(tuesday.json()["detail"])

    zero_point = client.post(
        "/predict",
        json={"point_id": 0, "week_start": ARCHIVE_WEEK},
    )
    assert zero_point.status_code == 422


# ---------------------------------------------------------------------------
# /weekly-lst
# ---------------------------------------------------------------------------


def test_weekly_lst_lists_sorted_districts_and_parses_metadata(
    client_factory,
):
    client = client_factory(FakeWeeklyRepository())

    response = client.get(f"/weekly-lst?week={WEEKLY_WEEK}")

    assert response.status_code == 200
    body = response.json()
    assert body["week"] == WEEKLY_WEEK
    assert body["source_table"] == "weekly_lst_prediction"
    assert body["available_weeks"] == ["2026-12-14", WEEKLY_WEEK]
    assert body["model_versions"] == [MODEL1_VERSION]
    assert [district["kecamatan"] for district in body["districts"]] == [
        "Blimbing",
        "Klojen",
        "Sukun",
    ]
    assert all(
        district["week_start"] == WEEKLY_WEEK
        for district in body["districts"]
    )
    assert body["districts"][0]["n_points"] == 16
    assert body["districts"][0]["predicted_lst_c"] == pytest.approx(31.550)
    assert body["districts"][2]["model_version"] is None
    assert any(
        "separate from the grid-point" in warning
        for warning in body["warnings"]
    )


def test_weekly_lst_defaults_to_latest_week_and_handles_empty_weeks(
    client_factory,
):
    client = client_factory(FakeWeeklyRepository())

    latest = client.get("/weekly-lst")
    assert latest.status_code == 200
    assert latest.json()["week"] == WEEKLY_WEEK
    assert len(latest.json()["districts"]) == 3

    empty = client.get(f"/weekly-lst?week={EMPTY_WEEK}")
    assert empty.status_code == 200
    body = empty.json()
    assert body["week"] == EMPTY_WEEK
    assert body["districts"] == []
    assert body["model_versions"] == []
    assert any(
        f"No weekly LST prediction rows for {EMPTY_WEEK}" in warning
        for warning in body["warnings"]
    )

    empty_repository = FakeWeeklyRepository(district_rows=[])
    client_empty = client_factory(empty_repository)
    no_rows = client_empty.get("/weekly-lst")
    assert no_rows.status_code == 200
    assert no_rows.json()["week"] is None
    assert no_rows.json()["districts"] == []
    assert any(
        "No weekly LST predictions are available." in warning
        for warning in no_rows.json()["warnings"]
    )


def test_weekly_lst_validates_monday_week(client_factory):
    client = client_factory(FakeWeeklyRepository())

    tuesday = client.get("/weekly-lst?week=2026-12-22")
    assert tuesday.status_code == 422
    assert "Monday" in tuesday.json()["detail"]

    bad_format = client.get("/weekly-lst?week=not-a-date")
    assert bad_format.status_code == 422
    assert "ISO date" in bad_format.json()["detail"]


# ---------------------------------------------------------------------------
# /mitigations
# ---------------------------------------------------------------------------


def test_mitigations_exposes_develop_contract_and_threshold_rules(
    client_factory,
):
    client = client_factory(FakeWeeklyRepository())

    response = client.get(
        f"/mitigations?point_id=101&week={ARCHIVE_WEEK}"
    )

    assert response.status_code == 200
    body = response.json()
    assert body["point_id"] == 101
    assert body["week_start"] == ARCHIVE_WEEK
    assert body["model1_status"] == "available"
    assert body["model2_status"] == "available"
    assert body["model1_predicted_lst_c"] == pytest.approx(32.7)
    assert body["model2_predicted_anomaly_c"] == pytest.approx(0.0)
    assert body["model1_calibration"]["status"] == "uncalibrated"
    assert body["dataset_version"]["version_code"] == "training_v3_test"
    assert body["quality"]["status"] == "complete"
    assert body["heat_context"]["lst_category"] == "moderate"
    assert body["heat_context"]["anomaly_category"] == "near_city_average"
    assert "Satellite LST is not air temperature" in (
        body["heat_context"]["summary"]
    )
    assert any(
        "Road density / surface-material feature" in item
        for item in body["missing_inputs"]
    )
    assert all(
        "Model 1 predicted LST" not in item
        for item in body["missing_inputs"]
    )
    assert all(
        "Model 2 spatial anomaly" not in item
        for item in body["missing_inputs"]
    )
    assert any(
        "rule-based planning options" in warning
        for warning in body["warnings"]
    )

    recommendations = {
        item["id"]: item for item in body["recommendations"]
    }
    assert "greening-low-ndvi" in recommendations
    assert "cool-surfaces-builtup" in recommendations
    low_ndvi = recommendations["greening-low-ndvi"]
    assert low_ndvi["origin"] == "data_driven"
    assert low_ndvi["priority"] == "high"
    assert low_ndvi["planning_eligible"] is True
    assert low_ndvi["data_status"] == "sufficient"
    assert low_ndvi["evidence"]
    assert low_ndvi["evidence"][0]["feature"] == "ndvi"
    builtup = recommendations["cool-surfaces-builtup"]
    assert builtup["origin"] == "data_driven"
    assert builtup["evidence"][0]["feature"] == "ndbi"

    origins = {item["origin"] for item in body["recommendations"]}
    assert {"data_driven", "contextual", "personal_protection"} <= origins
    assert len(recommendations) == len(body["recommendations"])


def test_mitigations_uses_preservation_rule_for_high_ndvi_and_high_lst(
    client_factory,
):
    client = client_factory(FakeWeeklyRepository())

    response = client.get(
        f"/mitigations?point_id=103&week={ARCHIVE_WEEK}"
    )

    assert response.status_code == 200
    body = response.json()
    assert body["model1_predicted_lst_c"] == pytest.approx(38.48)
    assert body["model2_predicted_anomaly_c"] == pytest.approx(-0.55)
    assert body["heat_context"]["lst_category"] == "high"
    assert body["heat_context"]["anomaly_category"] == "cooler_than_city"

    ids = {item["id"] for item in body["recommendations"]}
    assert "greening-protect-existing" in ids
    assert "heat-exposure-management" in ids
    assert "anomaly-cooler-context" in ids
    assert "greening-low-ndvi" not in ids
    assert "cool-surfaces-builtup" not in ids


def test_mitigations_reports_missing_inputs_when_source_rows_are_absent(
    client_factory,
):
    client = client_factory(FakeWeeklyRepository())

    response = client.get(
        f"/mitigations?point_id=101&week={WEEKLY_WEEK}"
    )

    assert response.status_code == 200
    body = response.json()
    assert body["model1_status"] == "no_source_row"
    assert body["model2_status"] == "no_source_row"
    assert body["model1_predicted_lst_c"] is None
    assert body["model2_predicted_anomaly_c"] is None
    assert body["quality"]["status"] == "no_source"
    assert body["heat_context"]["lst_category"] == "unavailable"
    assert body["heat_context"]["anomaly_category"] == "unavailable"
    assert any(
        "Model 1 predicted LST" in item
        for item in body["missing_inputs"]
    )
    assert any(
        "Model 2 spatial anomaly" in item
        for item in body["missing_inputs"]
    )
    assert all(
        item["origin"] != "data_driven"
        for item in body["recommendations"]
    )


# ---------------------------------------------------------------------------
# /hotspots
# ---------------------------------------------------------------------------


def test_hotspots_ranks_points_against_city_mean_and_respects_limit(
    client_factory,
):
    client = client_factory(FakeWeeklyRepository())

    response = client.get(
        f"/hotspots?week={ARCHIVE_WEEK}&model=both&limit=3"
    )

    assert response.status_code == 200
    body = response.json()
    assert body["source_table"] == MODEL1_TABLE
    assert body["ranked_points"] == len(POINTS)
    assert [point["point_id"] for point in body["points"]] == [103, 102, 101]
    assert [point["rank"] for point in body["points"]] == [1, 2, 3]
    assert body["city_mean_lst_c"] == pytest.approx(
        sum(ARCHIVE_EXPECTED_LST.values()) / len(POINTS)
    )
    assert [
        point["predicted_lst_c"] for point in body["points"]
    ] == pytest.approx(
        [ARCHIVE_EXPECTED_LST[pid] for pid in (103, 102, 101)]
    )
    assert [point["relation_to_city_mean"] for point in body["points"]] == [
        "above_city_mean",
        "above_city_mean",
        "below_city_mean",
    ]
    assert all(
        point["predicted_anomaly_c"]
        == pytest.approx(ARCHIVE_EXPECTED_ANOMALY[point["point_id"]])
        for point in body["points"]
    )

    limited = client.get(
        f"/hotspots?week={ARCHIVE_WEEK}&model=both&limit=1"
    )
    assert limited.status_code == 200
    assert [point["point_id"] for point in limited.json()["points"]] == [103]
    assert limited.json()["ranked_points"] == len(POINTS)

    invalid_limit = client.get(f"/hotspots?week={ARCHIVE_WEEK}&limit=0")
    assert invalid_limit.status_code == 422


def test_hotspots_uses_weekly_point_source_on_fallback_week(
    client_factory,
):
    client = client_factory(FakeWeeklyRepository())

    response = client.get(f"/hotspots?week={WEEKLY_WEEK}&model=both&limit=3")

    assert response.status_code == 200
    body = response.json()
    assert body["source_table"] == "weekly_lst_prediction_point"
    assert [point["point_id"] for point in body["points"]] == [103, 102, 101]
    assert body["points"][0]["predicted_lst_c"] == pytest.approx(
        WEEKLY_EXPECTED_LST[103]
    )
    assert all(
        point["predicted_anomaly_c"] is None for point in body["points"]
    )


# ---------------------------------------------------------------------------
# End-to-end consistency across the weekly v1 endpoints
# ---------------------------------------------------------------------------


def test_end_to_end_weekly_v1_flow_is_consistent_across_endpoints(
    client_factory,
):
    bundles, _ = _shap_bundles()
    client = client_factory(FakeWeeklyRepository(), bundles)

    weeks = client.get("/weeks/available?model=both").json()["shared_weeks"]
    assert weeks == [ARCHIVE_WEEK, WEEKLY_WEEK]

    archive_heatmap = client.get(
        f"/heatmap?week={ARCHIVE_WEEK}&model=both"
    ).json()
    archive_points = {
        point["point_id"]: point for point in archive_heatmap["points"]
    }
    archive_predict = client.post(
        "/predict",
        json={"point_id": 102, "week_start": ARCHIVE_WEEK},
    ).json()
    assert archive_predict["model1"]["value_c"] == pytest.approx(
        archive_points[102]["predicted_lst_c"]
    )
    assert archive_predict["model2"]["value_c"] == pytest.approx(
        archive_points[102]["predicted_anomaly_c"]
    )
    assert archive_predict["model1"]["source_table"] == (
        archive_heatmap["layers"]["model1"]["source_table"]
    )

    weekly_heatmap = client.get(
        f"/heatmap?week={WEEKLY_WEEK}&model=both"
    ).json()
    weekly_points = {
        point["point_id"]: point for point in weekly_heatmap["points"]
    }
    weekly_predict = client.post(
        "/predict",
        json={"point_id": 102, "week_start": WEEKLY_WEEK},
    ).json()
    assert weekly_predict["model1"]["value_c"] == pytest.approx(
        weekly_points[102]["predicted_lst_c"]
    )
    assert weekly_predict["model1"]["source_table"] == (
        weekly_heatmap["layers"]["model1"]["source_table"]
    )
    assert weekly_predict["model2"]["status"] == "not_available"

    hotspots = client.get(
        f"/hotspots?week={ARCHIVE_WEEK}&model=both&limit=1"
    ).json()
    top_point = max(
        archive_points.values(), key=lambda point: point["predicted_lst_c"]
    )
    assert hotspots["points"][0]["point_id"] == top_point["point_id"]
    assert hotspots["source_table"] == (
        archive_heatmap["layers"]["model1"]["source_table"]
    )

    mitigations = client.get(
        f"/mitigations?point_id=102&week={ARCHIVE_WEEK}"
    ).json()
    assert mitigations["model1_predicted_lst_c"] == pytest.approx(
        archive_predict["model1"]["value_c"]
    )
    assert mitigations["model2_predicted_anomaly_c"] == pytest.approx(
        archive_predict["model2"]["value_c"]
    )
    assert mitigations["dataset_version"] == (
        archive_heatmap["dataset_version"]
    )

    district_outlook = client.get(
        f"/weekly-lst?week={WEEKLY_WEEK}"
    ).json()
    assert district_outlook["week"] == WEEKLY_WEEK
    assert WEEKLY_WEEK in weeks
    assert WEEKLY_WEEK in district_outlook["available_weeks"]
    assert all(
        date.fromisoformat(item).weekday() == 0
        for item in district_outlook["available_weeks"]
    )
    assert [
        district["kecamatan"] for district in district_outlook["districts"]
    ] == ["Blimbing", "Klojen", "Sukun"]
