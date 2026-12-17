"""API request and response schemas for UrbanHeat AI."""

import datetime as _dt

from pydantic import BaseModel, Field, field_validator


class HealthResponse(BaseModel):
    status: str
    version: str
    api: str
    database: dict[str, object]
    models: dict[str, object]


class WeekAvailability(BaseModel):
    week: _dt.date
    point_count: int
    source: str
    complete_points: int = 0
    incomplete_points: int = 0
    valid_label_points: int = 0
    invalid_label_points: int = 0
    is_full_week: bool | None = None
    label_valid: bool | None = None
    n_real_days_min: int | None = None
    evaluation_status: str
    evaluation_period_start: _dt.date
    evaluation_period_end: _dt.date


class WeeksResponse(BaseModel):
    requested_model: str
    point_id: int | None = None
    weeks: dict[str, list[WeekAvailability]]
    shared_weeks: list[_dt.date] | None = None
    notes: list[str] = Field(default_factory=list)


class HeatmapLayerStatus(BaseModel):
    source_table: str
    week_column: str
    available_points: int
    missing_points: int
    notes: list[str] = Field(default_factory=list)
    complete_points: int = 0
    incomplete_points: int = 0
    valid_label_points: int = 0
    invalid_label_points: int = 0
    is_full_week: bool | None = None
    label_valid: bool | None = None
    n_real_days_min: int | None = None


class DatasetVersionMetadata(BaseModel):
    id: str
    version_code: str
    status: str
    grid_count: int


class EvaluationMetadata(BaseModel):
    status: str
    period_start: _dt.date
    period_end: _dt.date


class PredictionQuality(BaseModel):
    week: _dt.date
    is_full_week: bool | None = None
    label_valid: bool | None = None
    n_real_days: int | None = None
    evaluation: EvaluationMetadata
    status: str


class CalibrationMetadata(BaseModel):
    status: str
    applied: bool = False
    raw_value_c: float | None = None
    calibrated_value_c: float | None = None
    surface_category: str = "unknown"
    calibration_version: str
    provenance: str
    explanation: str
    reference_sample_count: int | None = None
    min_required_samples: int | None = None


class ShapFactor(BaseModel):
    feature: str
    title: str
    value: float | None = None
    contribution_celsius: float
    percentage: int
    direction: str
    impact_label: str


class HeatmapPoint(BaseModel):
    point_id: int
    latitude: float
    longitude: float
    predicted_lst_c: float | None = None
    predicted_anomaly_c: float | None = None
    lst_status: str
    anomaly_status: str
    lst_calibration_status: str | None = None
    lst_surface_category: str | None = None
    observed_lst_c: float | None = None
    observed_label: str = "lst_weekly_real: historical observed LST, not a prediction"
    model_version: str | None = None
    is_full_week: bool | None = None
    label_valid: bool | None = None
    n_real_days: int | None = None


class HeatmapResponse(BaseModel):
    week: _dt.date
    weekday: str
    requested_models: list[str]
    grid_points: int
    returned_points: int
    points: list[HeatmapPoint]
    layers: dict[str, HeatmapLayerStatus]
    warnings: list[str] = Field(default_factory=list)
    dataset_version: DatasetVersionMetadata
    evaluation: EvaluationMetadata
    quality: PredictionQuality
    model1_calibration: CalibrationMetadata | None = None
    model_versions: list[str] = Field(default_factory=list)


class PredictRequest(BaseModel):
    point_id: int = Field(gt=0)
    week_start: _dt.date

    @field_validator("week_start")
    @classmethod
    def require_monday(cls, value: _dt.date) -> _dt.date:
        if value.weekday() != 0:
            raise ValueError("week_start must be a Monday (Monday-based week)")
        return value


class ShapFactor(BaseModel):
    feature: str
    title: str
    value: float | None = None
    contribution_celsius: float
    percentage: int
    direction: str
    impact_label: str


class ModelOutput(BaseModel):
    status: str
    model_version: str | None = None
    target: str | None = None
    unit: str | None = None
    value_c: float | None = None
    source_table: str | None = None
    features: list[str] = Field(default_factory=list)
    feature_values: dict[str, object] = Field(default_factory=dict)
    shap_factors: list[ShapFactor] = Field(default_factory=list)
    shap_base_value_c: float | None = None
    shap_notes: list[str] = Field(default_factory=list)
    notes: list[str] = Field(default_factory=list)
    calibration: CalibrationMetadata | None = None


class PredictResponse(BaseModel):
    point_id: int
    week_start: _dt.date
    latitude: float | None = None
    longitude: float | None = None
    model1: ModelOutput
    model2: ModelOutput
    warnings: list[str] = Field(default_factory=list)
    prediction_persisted: bool = False
    dataset_version: DatasetVersionMetadata
    quality: PredictionQuality


class HotspotPoint(BaseModel):
    rank: int
    point_id: int
    latitude: float
    longitude: float
    predicted_lst_c: float
    predicted_anomaly_c: float | None = None
    relation_to_city_mean: str
    source_table: str


class HotspotsResponse(BaseModel):
    week: _dt.date
    weekday: str
    model: list[str]
    source_table: str
    grid_points: int
    ranked_points: int
    city_mean_lst_c: float | None = None
    points: list[HotspotPoint]
    warnings: list[str] = Field(default_factory=list)
    dataset_version: DatasetVersionMetadata
    evaluation: EvaluationMetadata
    quality: PredictionQuality
    model1_calibration: CalibrationMetadata | None = None


class GridPoint(BaseModel):
    point_id: int
    latitude: float
    longitude: float
    columns: dict[str, object] = Field(default_factory=dict)


class Observation(BaseModel):
    date: _dt.date | None = None
    point_id: int | None = None
    latitude: float | None = None
    longitude: float | None = None
    value_c: float | None = None
    value_column: str | None = None
    source_table: str
    source: str | None = None
    raw: dict[str, object] = Field(default_factory=dict)


class ObservationsResponse(BaseModel):
    source_table: str
    count: int
    truncated: bool
    rows: list[Observation]
    notes: list[str] = Field(default_factory=list)


class WeeklyLstDistrict(BaseModel):
    kecamatan: str
    week_start: _dt.date
    n_points: int | None = None
    predicted_lst_c: float | None = None
    model_version: str | None = None


class WeeklyLstResponse(BaseModel):
    week: _dt.date | None = None
    source_table: str
    districts: list[WeeklyLstDistrict]
    available_weeks: list[_dt.date] = Field(default_factory=list)
    model_versions: list[str] = Field(default_factory=list)
    warnings: list[str] = Field(default_factory=list)


class MitigationEvidence(BaseModel):
    source: str
    feature: str | None = None
    label: str
    value: float | None = None
    unit: str | None = None
    note: str = ""


class MitigationRecommendation(BaseModel):
    id: str
    category: str
    title: str
    priority: str = "medium"
    target: str
    impact: str
    description: str
    badge: str
    details: str
    implementation_steps: list[str] = Field(default_factory=list)
    reason: str = ""
    origin: str = "data_driven"
    planning_eligible: bool = True
    evidence: list[MitigationEvidence] = Field(default_factory=list)
    data_status: str = "sufficient"


class HeatContextSummary(BaseModel):
    lst_category: str = "unavailable"
    anomaly_category: str = "unavailable"
    lst_c: float | None = None
    anomaly_c: float | None = None
    summary: str = ""


class MitigationsResponse(BaseModel):
    point_id: int
    week_start: _dt.date
    latitude: float | None = None
    longitude: float | None = None
    model1_status: str
    model2_status: str
    model1_predicted_lst_c: float | None = None
    model2_predicted_anomaly_c: float | None = None
    model1_calibration: CalibrationMetadata | None = None
    heat_context: HeatContextSummary = Field(default_factory=HeatContextSummary)
    recommendations: list[MitigationRecommendation] = Field(default_factory=list)
    missing_inputs: list[str] = Field(default_factory=list)
    notes: list[str] = Field(default_factory=list)
    warnings: list[str] = Field(default_factory=list)
    dataset_version: DatasetVersionMetadata
    quality: PredictionQuality
