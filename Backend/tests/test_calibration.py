"""Tests for the surface-based Model 1 calibration foundation.

IMPORTANT: Any calibrated parameters used in this file are SYNTHETIC TEST
FIXTURES ONLY (explicitly labelled ``SYNTHETIC_TEST_FIXTURE``). They are
not scientific or production reference data.
"""

from __future__ import annotations

from datetime import date
import math

from fastapi.testclient import TestClient
import numpy as np
import pandas as pd

from api.app import app
from api.calibration import (
    CALIBRATION_STATUSES,
    DEFAULT_CALIBRATION_REGISTRY,
    CalibrationRegistry,
    ReferenceDatasetMetadata,
    SurfaceCalibrationParameters,
    SurfaceMetadata,
    calibrate_model1_prediction,
    resolve_surface_category,
)
from api.dependencies import get_model_bundles, get_repository


def _synthetic_reference(
    *,
    sample_count: int = 45,
    min_required_samples: int = 30,
    independent_from_modis: bool = True,
    temporal_validation_passed: bool = True,
    spatial_validation_passed: bool = True,
    temporal_coverage_start: date = date(2026, 1, 1),
    temporal_coverage_end: date = date(2026, 12, 31),
    spatial_bounds: tuple[float, float, float, float] = (-8.10, -7.85, 112.55, 112.75),
) -> ReferenceDatasetMetadata:
    return ReferenceDatasetMetadata(
        source_name="SYNTHETIC_TEST_FIXTURE_RADIOMETER",
        independent_from_modis=independent_from_modis,
        sample_count=sample_count,
        min_required_samples=min_required_samples,
        temporal_coverage_start=temporal_coverage_start,
        temporal_coverage_end=temporal_coverage_end,
        spatial_bounds=spatial_bounds,
        temporal_validation_passed=temporal_validation_passed,
        spatial_validation_passed=spatial_validation_passed,
        uncertainty_c=0.4,
        provenance_notes="SYNTHETIC_TEST_FIXTURE: for unit testing only, not real data.",
    )


def _synthetic_registry(
    params: SurfaceCalibrationParameters,
) -> CalibrationRegistry:
    return CalibrationRegistry(
        calibration_version="synthetic-test-v1",
        provenance="SYNTHETIC_TEST_FIXTURE: unit test registry, not production.",
        parameters_by_surface={params.surface_category: params},
    )


def test_default_registry_returns_uncalibrated_fallback() -> None:
    raw_lst = 31.25
    result = calibrate_model1_prediction(
        raw_lst,
        SurfaceMetadata(point_id=12, latitude=-7.98, longitude=112.63, ndvi=0.15, ndbi=0.12),
    )
    assert result.status == "uncalibrated"
    assert result.applied is False
    assert result.raw_model1_lst_c == raw_lst
    assert result.calibrated_lst_c == raw_lst
    assert result.calibration_version == DEFAULT_CALIBRATION_REGISTRY.calibration_version
    assert "global Model 1 offset_c is not reused" in result.provenance
    assert result.surface_category == "urban_builtup"


def test_unsupported_surface_preserves_raw_prediction() -> None:
    params = SurfaceCalibrationParameters(
        surface_category="urban_builtup",
        slope=0.98,
        intercept_c=-0.5,
        validated=True,
        reference_metadata=_synthetic_reference(),
    )
    registry = _synthetic_registry(params)
    result = calibrate_model1_prediction(
        29.4,
        SurfaceMetadata(landcover_class="glacier_ice"),
        registry=registry,
    )
    assert result.status == "unsupported_surface"
    assert result.applied is False
    assert result.calibrated_lst_c == 29.4


def test_missing_surface_metadata_returns_unsupported_surface_when_registry_populated() -> None:
    params = SurfaceCalibrationParameters(
        surface_category="urban_builtup",
        slope=0.98,
        intercept_c=-0.5,
        validated=True,
        reference_metadata=_synthetic_reference(),
    )
    registry = _synthetic_registry(params)
    result = calibrate_model1_prediction(
        30.0,
        SurfaceMetadata(point_id=5),
        registry=registry,
    )
    assert resolve_surface_category(SurfaceMetadata(point_id=5)) == "unknown"
    assert result.status == "unsupported_surface"
    assert result.applied is False
    assert result.calibrated_lst_c == 30.0


def test_insufficient_reference_samples_blocks_calibration() -> None:
    params = SurfaceCalibrationParameters(
        surface_category="vegetated",
        slope=1.02,
        intercept_c=0.3,
        validated=True,
        reference_metadata=_synthetic_reference(sample_count=12, min_required_samples=30),
    )
    result = calibrate_model1_prediction(
        27.5,
        SurfaceMetadata(landcover_class="vegetation", latitude=-7.95, longitude=112.62),
        registry=_synthetic_registry(params),
    )
    assert result.status == "insufficient_reference_samples"
    assert result.applied is False
    assert result.calibrated_lst_c == 27.5
    assert result.reference_sample_count == 12
    assert result.min_required_samples == 30


def test_invalid_coefficients_block_calibration() -> None:
    for bad_slope, bad_intercept in [
        (0.0, 1.0),
        (-1.0, 0.5),
        (math.nan, 0.0),
        (1.0, math.inf),
        (1.0, 25.0),  # exceeds max_abs_adjustment_c=15.0
    ]:
        params = SurfaceCalibrationParameters(
            surface_category="urban_builtup",
            slope=bad_slope,
            intercept_c=bad_intercept,
            validated=True,
            reference_metadata=_synthetic_reference(),
        )
        result = calibrate_model1_prediction(
            32.0,
            SurfaceMetadata(
                surface_category="urban_builtup",
                latitude=-7.98,
                longitude=112.63,
                observation_date=date(2026, 6, 1),
            ),
            registry=_synthetic_registry(params),
        )
        assert result.status == "invalid_calibration_parameters"
        assert result.applied is False
        assert result.calibrated_lst_c == 32.0


def test_outside_temporal_or_spatial_scope_blocks_calibration() -> None:
    params = SurfaceCalibrationParameters(
        surface_category="urban_builtup",
        slope=0.95,
        intercept_c=1.0,
        validated=True,
        reference_metadata=_synthetic_reference(),
    )
    registry = _synthetic_registry(params)

    # Outside spatial bounds
    spatial_res = calibrate_model1_prediction(
        31.0,
        SurfaceMetadata(
            surface_category="urban_builtup",
            latitude=-6.20,
            longitude=106.80,
            observation_date=date(2026, 6, 1),
        ),
        registry=registry,
    )
    assert spatial_res.status == "outside_calibration_scope"
    assert spatial_res.applied is False
    assert spatial_res.calibrated_lst_c == 31.0

    # Outside temporal coverage
    temporal_res = calibrate_model1_prediction(
        31.0,
        SurfaceMetadata(
            surface_category="urban_builtup",
            latitude=-7.98,
            longitude=112.63,
            observation_date=date(2025, 1, 6),
        ),
        registry=registry,
    )
    assert temporal_res.status == "outside_calibration_scope"
    assert temporal_res.applied is False
    assert temporal_res.calibrated_lst_c == 31.0


def test_valid_calibration_with_synthetic_fixture_applies_correction_and_provenance() -> None:
    params = SurfaceCalibrationParameters(
        surface_category="urban_builtup",
        slope=0.95,
        intercept_c=0.80,
        validated=True,
        reference_metadata=_synthetic_reference(sample_count=50, min_required_samples=30),
    )
    registry = _synthetic_registry(params)
    result = calibrate_model1_prediction(
        32.0,
        SurfaceMetadata(
            point_id=12,
            latitude=-7.98,
            longitude=112.63,
            ndvi=0.12,
            ndbi=0.18,
            observation_date=date(2026, 6, 1),
        ),
        registry=registry,
    )
    assert result.status == "calibrated"
    assert result.status in CALIBRATION_STATUSES
    assert result.applied is True
    assert result.raw_model1_lst_c == 32.0
    assert math.isclose(result.calibrated_lst_c, 0.95 * 32.0 + 0.80, rel_tol=1e-9)
    assert result.calibration_version == "synthetic-test-v1"
    assert "SYNTHETIC_TEST_FIXTURE" in result.provenance
    assert result.reference_sample_count == 50
    assert result.min_required_samples == 30


def test_truthy_non_bool_flags_and_missing_scope_bounds_never_activate_calibration() -> None:
    surface = SurfaceMetadata(
        surface_category="urban_builtup",
        latitude=-7.98,
        longitude=112.63,
        observation_date=date(2026, 6, 1),
    )

    # Non-boolean truthy validated flag must be rejected
    non_bool_validated = SurfaceCalibrationParameters(
        surface_category="urban_builtup",
        slope=0.95,
        intercept_c=0.5,
        validated="true",  # type: ignore[arg-type]
        reference_metadata=_synthetic_reference(),
    )
    res1 = calibrate_model1_prediction(31.0, surface, registry=_synthetic_registry(non_bool_validated))
    assert res1.status == "uncalibrated"
    assert res1.applied is False
    assert res1.calibrated_lst_c == 31.0

    # Non-boolean truthy temporal_validation_passed must be rejected
    non_bool_temp = SurfaceCalibrationParameters(
        surface_category="urban_builtup",
        slope=0.95,
        intercept_c=0.5,
        validated=True,
        reference_metadata=_synthetic_reference(temporal_validation_passed=1),  # type: ignore[arg-type]
    )
    res2 = calibrate_model1_prediction(31.0, surface, registry=_synthetic_registry(non_bool_temp))
    assert res2.status == "outside_calibration_scope"
    assert res2.applied is False
    assert res2.calibrated_lst_c == 31.0

    # Missing observation_date must not bypass temporal scope check
    valid_params = SurfaceCalibrationParameters(
        surface_category="urban_builtup",
        slope=0.95,
        intercept_c=0.5,
        validated=True,
        reference_metadata=_synthetic_reference(),
    )
    res3 = calibrate_model1_prediction(
        31.0,
        SurfaceMetadata(surface_category="urban_builtup", latitude=-7.98, longitude=112.63),
        registry=_synthetic_registry(valid_params),
    )
    assert res3.status == "outside_calibration_scope"
    assert res3.applied is False
    assert res3.calibrated_lst_c == 31.0

    # Inverted spatial_bounds must be rejected as invalid_calibration_parameters
    bad_bounds = SurfaceCalibrationParameters(
        surface_category="urban_builtup",
        slope=0.95,
        intercept_c=0.5,
        validated=True,
        reference_metadata=_synthetic_reference(spatial_bounds=(-7.8, -8.1, 112.5, 112.7)),
    )
    res4 = calibrate_model1_prediction(31.0, surface, registry=_synthetic_registry(bad_bounds))
    assert res4.status == "invalid_calibration_parameters"
    assert res4.applied is False
    assert res4.calibrated_lst_c == 31.0

    # Negative uncertainty_c must be rejected
    bad_unc = SurfaceCalibrationParameters(
        surface_category="urban_builtup",
        slope=0.95,
        intercept_c=0.5,
        validated=True,
        reference_metadata=ReferenceDatasetMetadata(
            source_name="SYNTHETIC_TEST_FIXTURE_RADIOMETER",
            independent_from_modis=True,
            sample_count=45,
            min_required_samples=30,
            temporal_coverage_start=date(2026, 1, 1),
            temporal_coverage_end=date(2026, 12, 31),
            spatial_bounds=(-8.10, -7.85, 112.55, 112.75),
            temporal_validation_passed=True,
            spatial_validation_passed=True,
            uncertainty_c=-0.1,
        ),
    )
    res5 = calibrate_model1_prediction(31.0, surface, registry=_synthetic_registry(bad_unc))
    assert res5.status == "invalid_calibration_parameters"
    assert res5.applied is False
    assert res5.calibrated_lst_c == 31.0


class _DummyEstimator:
    def __init__(self, value: float) -> None:
        self._value = value

    def predict(self, frame: pd.DataFrame) -> np.ndarray:
        return np.full(len(frame), self._value, dtype=float)


class _FakeRepo:
    def active_dataset_version(self) -> dict[str, object]:
        return {
            "id": "ver-1",
            "version_code": "v1_fixed",
            "status": "active",
            "grid_count": 1,
        }

    def fetch_grid_points(self) -> list[dict[str, object]]:
        return [{"point_id": 12, "latitude": -7.98, "longitude": 112.63}]

    def fetch_point(self, point_id: int) -> dict[str, object] | None:
        if point_id == 12:
            return {"point_id": 12, "latitude": -7.98, "longitude": 112.63}
        return None

    def fetch_model1_rows(
        self, week: str, features: list[str], point_id: int | None = None
    ) -> pd.DataFrame:
        return pd.DataFrame(
            [
                {
                    "point_id": 12,
                    "week": week,
                    "week_start": week,
                    "latitude": -7.98,
                    "longitude": 112.63,
                    "ndvi": 0.14,
                    "ndbi": 0.11,
                    "aqua_share": 0.5,
                    "doy_sin": 0.1,
                    "doy_cos": 0.9,
                    "lst_weekly_real": 30.2,
                }
            ]
        )

    def fetch_model2_rows(
        self, week: str, features: list[str], point_id: int | None = None
    ) -> pd.DataFrame:
        return pd.DataFrame(
            [
                {
                    "point_id": 12,
                    "week_start": week,
                    "latitude": -7.98,
                    "longitude": 112.63,
                    "ndvi": 0.14,
                    "ndbi": 0.11,
                    "is_full_week": True,
                    "label_valid": True,
                    "n_real_days": 7,
                }
            ]
        )


def test_api_endpoints_expose_uncalibrated_model1_and_keep_model2_unchanged() -> None:
    fake_bundles = {
        "model1": {
            "model": _DummyEstimator(31.5),
            "offset_c": 0.5,
            "features": [
                "latitude",
                "longitude",
                "ndvi",
                "ndbi",
                "aqua_share",
                "doy_sin",
                "doy_cos",
            ],
            "model_version": "model1_test",
            "target": "lst_weekly_real",
        },
        "model2": {
            "model": _DummyEstimator(1.75),
            "features": ["latitude", "longitude", "ndvi", "ndbi"],
            "model_version": "model2_test",
            "target": "spatial_anomaly",
        },
    }
    app.dependency_overrides[get_repository] = lambda: _FakeRepo()
    app.dependency_overrides[get_model_bundles] = lambda: fake_bundles
    try:
        client = TestClient(app)

        predict_res = client.post(
            "/predict", json={"point_id": 12, "week_start": "2026-05-04"}
        )
        assert predict_res.status_code == 200
        body = predict_res.json()
        # Model 1: 31.5 - 0.5 = 31.0, uncalibrated
        assert body["model1"]["value_c"] == 31.0
        assert body["model1"]["calibration"]["status"] == "uncalibrated"
        assert body["model1"]["calibration"]["applied"] is False
        assert body["model1"]["calibration"]["raw_value_c"] == 31.0
        assert body["model1"]["calibration"]["calibrated_value_c"] == 31.0
        assert body["model1"]["calibration"]["surface_category"] == "urban_builtup"
        # Model 2 remains independent and untouched
        assert body["model2"]["value_c"] == 1.75
        assert body["model2"]["calibration"] is None

        heatmap_res = client.get("/heatmap?week=2026-05-04")
        assert heatmap_res.status_code == 200
        heatmap = heatmap_res.json()
        assert heatmap["model1_calibration"]["status"] == "uncalibrated"
        assert heatmap["model1_calibration"]["applied"] is False
        assert heatmap["points"][0]["lst_calibration_status"] == "uncalibrated"
        assert heatmap["points"][0]["predicted_lst_c"] == 31.0
        assert heatmap["points"][0]["predicted_anomaly_c"] == 1.75

        hotspots_res = client.get("/hotspots?week=2026-05-04")
        assert hotspots_res.status_code == 200
        hotspots = hotspots_res.json()
        assert hotspots["model1_calibration"]["status"] == "uncalibrated"
        assert hotspots["points"][0]["predicted_lst_c"] == 31.0
        assert hotspots["points"][0]["predicted_anomaly_c"] == 1.75
    finally:
        app.dependency_overrides.clear()
