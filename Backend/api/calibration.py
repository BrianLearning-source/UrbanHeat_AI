"""Surface-based calibration foundation for Model 1 absolute LST.

This module defines the schema, applicability rules, provenance metadata, and
explicit uncalibrated fallback for surface-specific LST calibration.

Scientific boundary:
- Do NOT apply any surface correction unless validated calibration parameters
  backed by independent reference measurements exist.
- Do NOT reuse Model 1's global ``offset_c`` as a surface-specific correction.
- Model 2 (spatial anomaly) is an independent layer and is never modified here.
"""

from __future__ import annotations

from dataclasses import dataclass, field
from datetime import date
import math
from typing import Literal

CalibrationStatus = Literal[
    "calibrated",
    "uncalibrated",
    "insufficient_reference_samples",
    "unsupported_surface",
    "outside_calibration_scope",
    "invalid_calibration_parameters",
]

CALIBRATION_STATUSES: tuple[CalibrationStatus, ...] = (
    "calibrated",
    "uncalibrated",
    "insufficient_reference_samples",
    "unsupported_surface",
    "outside_calibration_scope",
    "invalid_calibration_parameters",
)

DEFAULT_MIN_REFERENCE_SAMPLES = 30

_LANDCOVER_TO_SURFACE: dict[str, str] = {
    "urban": "urban_builtup",
    "urban_builtup": "urban_builtup",
    "built-up": "urban_builtup",
    "built_up": "urban_builtup",
    "builtup": "urban_builtup",
    "impervious": "urban_builtup",
    "vegetation": "vegetated",
    "vegetated": "vegetated",
    "forest": "vegetated",
    "tree_cover": "vegetated",
    "trees": "vegetated",
    "cropland": "vegetated",
    "grassland": "vegetated",
    "bare": "bare_or_mixed",
    "bare_soil": "bare_or_mixed",
    "bare_or_mixed": "bare_or_mixed",
    "soil": "bare_or_mixed",
    "mixed": "bare_or_mixed",
    "water": "water_or_wetland",
    "wetland": "water_or_wetland",
    "water_or_wetland": "water_or_wetland",
}


def _finite_number(value: object) -> float | None:
    if value is None or isinstance(value, bool):
        return None
    try:
        number = float(value)
    except (TypeError, ValueError):
        return None
    return number if math.isfinite(number) else None


@dataclass(frozen=True)
class SurfaceMetadata:
    """Surface and spatial-temporal attributes available at inference time."""

    point_id: int | None = None
    latitude: float | None = None
    longitude: float | None = None
    ndvi: float | None = None
    ndbi: float | None = None
    landcover_class: str | None = None
    builtup_pct: float | None = None
    surface_category: str | None = None
    observation_date: date | None = None


@dataclass(frozen=True)
class ReferenceDatasetMetadata:
    """Metadata describing the independent reference dataset for calibration."""

    source_name: str
    independent_from_modis: bool
    sample_count: int
    min_required_samples: int = DEFAULT_MIN_REFERENCE_SAMPLES
    temporal_coverage_start: date | None = None
    temporal_coverage_end: date | None = None
    spatial_bounds: tuple[float, float, float, float] | None = None
    temporal_validation_passed: bool = False
    spatial_validation_passed: bool = False
    uncertainty_c: float | None = None
    provenance_notes: str = ""


@dataclass(frozen=True)
class SurfaceCalibrationParameters:
    """Linear calibration parameters (slope * lst_c + intercept_c) for a surface."""

    surface_category: str
    slope: float
    intercept_c: float
    validated: bool = False
    max_abs_adjustment_c: float = 15.0
    reference_metadata: ReferenceDatasetMetadata | None = None


@dataclass(frozen=True)
class CalibrationRegistry:
    """Versioned collection of surface-specific calibration parameters."""

    calibration_version: str = "uncalibrated-v1"
    provenance: str = (
        "No independent ground-truth reference dataset is available; "
        "Model 1 predictions are returned uncalibrated and the global "
        "Model 1 offset_c is not reused as a surface-specific correction."
    )
    parameters_by_surface: dict[str, SurfaceCalibrationParameters] = field(
        default_factory=dict
    )


@dataclass(frozen=True)
class CalibrationResult:
    """Outcome of attempting surface-based calibration on a Model 1 prediction."""

    status: CalibrationStatus
    raw_model1_lst_c: float
    calibrated_lst_c: float
    applied: bool
    surface_category: str
    calibration_version: str
    provenance: str
    explanation: str
    reference_sample_count: int | None = None
    min_required_samples: int | None = None


DEFAULT_CALIBRATION_REGISTRY = CalibrationRegistry()


def resolve_surface_category(surface: SurfaceMetadata) -> str:
    """Map available inference-time surface attributes to a surface category."""
    if surface.surface_category is not None and surface.surface_category.strip():
        return surface.surface_category.strip().lower()

    if surface.landcover_class is not None and surface.landcover_class.strip():
        normalized = surface.landcover_class.strip().lower()
        return _LANDCOVER_TO_SURFACE.get(normalized, f"unsupported:{normalized}")

    builtup_pct = _finite_number(surface.builtup_pct)
    ndvi = _finite_number(surface.ndvi)
    ndbi = _finite_number(surface.ndbi)

    if builtup_pct is not None and 0.0 <= builtup_pct <= 100.0:
        if builtup_pct >= 50.0:
            return "urban_builtup"
        if ndvi is not None and ndvi >= 0.35:
            return "vegetated"
        return "bare_or_mixed"

    if ndvi is not None and ndbi is not None:
        if ndbi > 0.0 and ndvi < 0.25:
            return "urban_builtup"
        if ndvi >= 0.35 and ndbi <= 0.0:
            return "vegetated"
        return "bare_or_mixed"

    return "unknown"


def _uncalibrated_result(
    *,
    status: CalibrationStatus,
    raw_lst_c: float,
    surface_category: str,
    registry: CalibrationRegistry,
    explanation: str,
    reference_sample_count: int | None = None,
    min_required_samples: int | None = None,
) -> CalibrationResult:
    return CalibrationResult(
        status=status,
        raw_model1_lst_c=raw_lst_c,
        calibrated_lst_c=raw_lst_c,
        applied=False,
        surface_category=surface_category,
        calibration_version=registry.calibration_version,
        provenance=registry.provenance,
        explanation=explanation,
        reference_sample_count=reference_sample_count,
        min_required_samples=min_required_samples,
    )


def calibrate_model1_prediction(
    raw_lst_c: float,
    surface: SurfaceMetadata,
    registry: CalibrationRegistry | None = None,
) -> CalibrationResult:
    """Safely evaluate and optionally apply surface calibration to Model 1 LST.

    Never modifies ``raw_lst_c`` unless validated parameters and all sample,
    temporal, spatial, and parameter sanity checks pass.
    """
    active_registry = registry or DEFAULT_CALIBRATION_REGISTRY
    raw_value = _finite_number(raw_lst_c)
    if raw_value is None:
        raise ValueError("Model 1 raw_lst_c must be a finite number.")

    surface_category = resolve_surface_category(surface)

    if not active_registry.parameters_by_surface:
        return _uncalibrated_result(
            status="uncalibrated",
            raw_lst_c=raw_value,
            surface_category=surface_category,
            registry=active_registry,
            explanation=(
                "Uncalibrated Model 1 satellite-derived LST prediction: no "
                "validated surface calibration parameters exist."
            ),
        )

    if surface_category == "unknown":
        return _uncalibrated_result(
            status="unsupported_surface",
            raw_lst_c=raw_value,
            surface_category=surface_category,
            registry=active_registry,
            explanation=(
                "Surface metadata is missing or insufficient to classify the "
                "surface category; returning uncalibrated Model 1 LST."
            ),
        )

    params = active_registry.parameters_by_surface.get(surface_category)
    if params is None:
        return _uncalibrated_result(
            status="unsupported_surface",
            raw_lst_c=raw_value,
            surface_category=surface_category,
            registry=active_registry,
            explanation=(
                f"No validated calibration parameters are registered for "
                f"surface category '{surface_category}'; returning uncalibrated "
                "Model 1 LST."
            ),
        )

    if params.surface_category.strip().lower() != surface_category:
        return _uncalibrated_result(
            status="invalid_calibration_parameters",
            raw_lst_c=raw_value,
            surface_category=surface_category,
            registry=active_registry,
            explanation=(
                f"Calibration parameter surface_category '{params.surface_category}' "
                f"does not match resolved surface '{surface_category}'; returning "
                "uncalibrated Model 1 LST."
            ),
        )

    slope = _finite_number(params.slope)
    intercept_c = _finite_number(params.intercept_c)
    max_adj = _finite_number(params.max_abs_adjustment_c)
    if (
        slope is None
        or intercept_c is None
        or max_adj is None
        or slope <= 0.0
        or max_adj <= 0.0
    ):
        return _uncalibrated_result(
            status="invalid_calibration_parameters",
            raw_lst_c=raw_value,
            surface_category=surface_category,
            registry=active_registry,
            explanation=(
                f"Calibration parameters for '{surface_category}' are invalid "
                "(non-finite, non-positive slope, or invalid adjustment bound); "
                "returning uncalibrated Model 1 LST."
            ),
        )

    ref = params.reference_metadata
    if (
        params.validated is not True
        or ref is None
        or ref.independent_from_modis is not True
        or not ref.source_name.strip()
    ):
        return _uncalibrated_result(
            status="uncalibrated",
            raw_lst_c=raw_value,
            surface_category=surface_category,
            registry=active_registry,
            explanation=(
                f"Calibration parameters for '{surface_category}' lack "
                "independent validated reference metadata; returning "
                "uncalibrated Model 1 LST."
            ),
            reference_sample_count=ref.sample_count if ref is not None else None,
            min_required_samples=(
                ref.min_required_samples if ref is not None else None
            ),
        )

    if (
        isinstance(ref.sample_count, bool)
        or not isinstance(ref.sample_count, int)
        or ref.sample_count < 0
        or isinstance(ref.min_required_samples, bool)
        or not isinstance(ref.min_required_samples, int)
        or ref.min_required_samples < 1
    ):
        return _uncalibrated_result(
            status="invalid_calibration_parameters",
            raw_lst_c=raw_value,
            surface_category=surface_category,
            registry=active_registry,
            explanation=(
                "Reference sample counts must be valid integers with "
                "min_required_samples >= 1; returning uncalibrated Model 1 LST."
            ),
        )

    if ref.uncertainty_c is not None:
        unc = _finite_number(ref.uncertainty_c)
        if unc is None or unc < 0.0:
            return _uncalibrated_result(
                status="invalid_calibration_parameters",
                raw_lst_c=raw_value,
                surface_category=surface_category,
                registry=active_registry,
                explanation=(
                    "Reference uncertainty_c must be finite and non-negative; "
                    "returning uncalibrated Model 1 LST."
                ),
                reference_sample_count=ref.sample_count,
                min_required_samples=ref.min_required_samples,
            )

    if ref.sample_count < ref.min_required_samples:
        return _uncalibrated_result(
            status="insufficient_reference_samples",
            raw_lst_c=raw_value,
            surface_category=surface_category,
            registry=active_registry,
            explanation=(
                f"Surface '{surface_category}' has {ref.sample_count} reference "
                f"samples, below the required minimum of "
                f"{ref.min_required_samples}; returning uncalibrated Model 1 LST."
            ),
            reference_sample_count=ref.sample_count,
            min_required_samples=ref.min_required_samples,
        )

    if (
        ref.temporal_validation_passed is not True
        or ref.spatial_validation_passed is not True
    ):
        return _uncalibrated_result(
            status="outside_calibration_scope",
            raw_lst_c=raw_value,
            surface_category=surface_category,
            registry=active_registry,
            explanation=(
                f"Calibration for '{surface_category}' has not passed both "
                "temporal and spatial validation; returning uncalibrated Model 1 LST."
            ),
            reference_sample_count=ref.sample_count,
            min_required_samples=ref.min_required_samples,
        )

    if (
        ref.temporal_coverage_start is None
        or ref.temporal_coverage_end is None
        or ref.temporal_coverage_start > ref.temporal_coverage_end
    ):
        return _uncalibrated_result(
            status="invalid_calibration_parameters",
            raw_lst_c=raw_value,
            surface_category=surface_category,
            registry=active_registry,
            explanation=(
                f"Calibration temporal coverage for '{surface_category}' is "
                "missing or inverted; returning uncalibrated Model 1 LST."
            ),
            reference_sample_count=ref.sample_count,
            min_required_samples=ref.min_required_samples,
        )

    if (
        surface.observation_date is None
        or surface.observation_date < ref.temporal_coverage_start
        or surface.observation_date > ref.temporal_coverage_end
    ):
        return _uncalibrated_result(
            status="outside_calibration_scope",
            raw_lst_c=raw_value,
            surface_category=surface_category,
            registry=active_registry,
            explanation=(
                f"Target date is missing or outside the calibrated temporal "
                f"range for '{surface_category}'; returning uncalibrated "
                "Model 1 LST."
            ),
            reference_sample_count=ref.sample_count,
            min_required_samples=ref.min_required_samples,
        )

    if ref.spatial_bounds is None or len(ref.spatial_bounds) != 4:
        return _uncalibrated_result(
            status="invalid_calibration_parameters",
            raw_lst_c=raw_value,
            surface_category=surface_category,
            registry=active_registry,
            explanation=(
                f"Calibration spatial bounds for '{surface_category}' are "
                "missing or malformed; returning uncalibrated Model 1 LST."
            ),
            reference_sample_count=ref.sample_count,
            min_required_samples=ref.min_required_samples,
        )

    min_lat = _finite_number(ref.spatial_bounds[0])
    max_lat = _finite_number(ref.spatial_bounds[1])
    min_lon = _finite_number(ref.spatial_bounds[2])
    max_lon = _finite_number(ref.spatial_bounds[3])
    if (
        min_lat is None
        or max_lat is None
        or min_lon is None
        or max_lon is None
        or min_lat > max_lat
        or min_lon > max_lon
        or min_lat < -90.0
        or max_lat > 90.0
        or min_lon < -180.0
        or max_lon > 180.0
    ):
        return _uncalibrated_result(
            status="invalid_calibration_parameters",
            raw_lst_c=raw_value,
            surface_category=surface_category,
            registry=active_registry,
            explanation=(
                f"Calibration spatial bounds for '{surface_category}' are "
                "invalid; returning uncalibrated Model 1 LST."
            ),
            reference_sample_count=ref.sample_count,
            min_required_samples=ref.min_required_samples,
        )

    lat = _finite_number(surface.latitude)
    lon = _finite_number(surface.longitude)
    if (
        lat is None
        or lon is None
        or not (min_lat <= lat <= max_lat and min_lon <= lon <= max_lon)
    ):
        return _uncalibrated_result(
            status="outside_calibration_scope",
            raw_lst_c=raw_value,
            surface_category=surface_category,
            registry=active_registry,
            explanation=(
                f"Point coordinates are missing or outside the calibrated "
                f"spatial bounds for '{surface_category}'; returning "
                "uncalibrated Model 1 LST."
            ),
            reference_sample_count=ref.sample_count,
            min_required_samples=ref.min_required_samples,
        )

    adjusted = slope * raw_value + intercept_c
    if not math.isfinite(adjusted) or abs(adjusted - raw_value) > max_adj:
        return _uncalibrated_result(
            status="invalid_calibration_parameters",
            raw_lst_c=raw_value,
            surface_category=surface_category,
            registry=active_registry,
            explanation=(
                f"Computed calibration adjustment for '{surface_category}' "
                "exceeded safety bounds or produced a non-finite value; "
                "returning uncalibrated Model 1 LST."
            ),
            reference_sample_count=ref.sample_count,
            min_required_samples=ref.min_required_samples,
        )

    return CalibrationResult(
        status="calibrated",
        raw_model1_lst_c=raw_value,
        calibrated_lst_c=adjusted,
        applied=True,
        surface_category=surface_category,
        calibration_version=active_registry.calibration_version,
        provenance=active_registry.provenance,
        explanation=(
            f"Validated surface calibration applied for '{surface_category}' "
            f"using {ref.source_name} (n={ref.sample_count})."
        ),
        reference_sample_count=ref.sample_count,
        min_required_samples=ref.min_required_samples,
    )
