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


class HeatmapPoint(BaseModel):
    point_id: int
    latitude: float
    longitude: float
    predicted_lst_c: float | None = None
    predicted_anomaly_c: float | None = None
    lst_status: str
    anomaly_status: str
    observed_lst_c: float | None = None
    observed_label: str = "lst_weekly_real: historical observed LST, not a prediction"
    model_version: str | None = None


class HeatmapResponse(BaseModel):
    week: _dt.date
    weekday: str
    requested_models: list[str]
    grid_points: int
    returned_points: int
    points: list[HeatmapPoint]
    layers: dict[str, HeatmapLayerStatus]
    warnings: list[str] = Field(default_factory=list)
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


class PredictResponse(BaseModel):
    point_id: int
    week_start: _dt.date
    latitude: float | None = None
    longitude: float | None = None
    model1: ModelOutput
    model2: ModelOutput
    warnings: list[str] = Field(default_factory=list)
    prediction_persisted: bool = False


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


class MitigationSuggestion(BaseModel):
    category: str
    title: str
    target: str
    impact: str
    description: str
    badge: str
    details: str


class MitigationsResponse(BaseModel):
    point_id: int
    week_start: _dt.date
    model_version: str | None = None
    basis: str
    feature_values: dict[str, object] = Field(default_factory=dict)
    mitigations: list[MitigationSuggestion] = Field(default_factory=list)
    notes: list[str] = Field(default_factory=list)
