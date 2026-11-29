from datetime import datetime, timezone

from fastapi import APIRouter, Depends, FastAPI
from fastapi.middleware.cors import CORSMiddleware

from . import config
from .api.routers.dataset_versions import (router as dataset_versions_router,)
from .errors import ApiError, register_error_handlers
from .schemas import (AreaDetailResponse, ErrorResponse, HotspotsResponse, Location,
                      PredictRequest, PredictResponse, HeatIntensitySummaryResponse)
from .services.explain import build_dimensions, build_factors, build_mitigations
from .services.predictor import DummyPredictor, HeatPredictor
from .services.heat_intensity import (DummyHeatIntensityProvider, HeatIntensityProvider)
from .api.routers.dataset_grid_points import (
    router as dataset_grid_points_router,
)
from .api.routers.dataset_observations import (
    router as dataset_observations_router,
)
from .api.dependencies import (
    get_heat_intensity_summary_use_case,
)

from .application.use_cases.get_heat_intensity_summary import (
    GetHeatIntensitySummaryUseCase,
)
from .api.routers.hotspots import (
    router as hotspots_router,
)
from .api.routers.area_details import (
    router as area_details_router,
)

app = FastAPI(title="UrbanHeat AI API", version="0.1.0",
              description="Prediction API untuk aplikasi UrbanHeat AI.")
register_error_handlers(app)

# CORS dibutuhkan hanya jika diuji dari browser/Flutter web. Aplikasi Android tidak memerlukannya.
app.add_middleware(CORSMiddleware, allow_origins=["*"], allow_methods=["*"], allow_headers=["*"])

# ====== BARIS YANG DIGANTI SAAT MODEL ASLI SIAP ======
_predictor: HeatPredictor = DummyPredictor()
# nanti: _predictor = RealPredictor("models/xgb_v1.joblib")
# =====================================================


def get_predictor() -> HeatPredictor:
    return _predictor


router = APIRouter(prefix="/v1")

@app.get("/health", tags=["system"])
def health(predictor: HeatPredictor = Depends(get_predictor)):
    """Dipakai untuk mengecek server hidup, dan oleh Flutter untuk mendeteksi API down."""
    return {"status": "ok", "model_version": predictor.model_version, "is_dummy": predictor.is_dummy}


@router.post("/predict", response_model=PredictResponse,
             responses={422: {"model": ErrorResponse}}, tags=["prediction"])
def predict(req: PredictRequest, predictor: HeatPredictor = Depends(get_predictor)):
    a = config.STUDY_AREA
    if not (a["lat_min"] <= req.latitude <= a["lat_max"] and a["lng_min"] <= req.longitude <= a["lng_max"]):
        raise ApiError(422, "OUT_OF_STUDY_AREA", "Lokasi berada di luar area studi UrbanHeat AI.")

    result = predictor.predict(req.latitude, req.longitude, req.date)
    return PredictResponse(
        location=Location(latitude=req.latitude, longitude=req.longitude),
        date=req.date,
        predicted_lst_celsius=result.lst_celsius,
        base_value_celsius=result.base_value_celsius,
        risk_level=config.risk_level_from_lst(result.lst_celsius),
        factors=build_factors(result.factors),
        dimensions=build_dimensions(result.factors),
        mitigations=build_mitigations(result.factors),
        model_version=predictor.model_version,
        is_dummy=predictor.is_dummy,
        generated_at=datetime.now(timezone.utc),
    )

@router.get("/heat-intensity/summary", response_model=HeatIntensitySummaryResponse, tags=["dashboard"],)
def heat_intensity_summary(use_case: GetHeatIntensitySummaryUseCase = Depends(get_heat_intensity_summary_use_case),):

    result = use_case.execute()

    if result is None:
        raise ApiError(
            503,
            "HEAT_INTENSITY_DATA_UNAVAILABLE",
            "Tidak Ditemukan dataset yang memenuhi"
            "persyaratan kelengkapan observasi",
        )

    return HeatIntensitySummaryResponse(scope="CITY_WIDE", area_name="Kota Malang", lst_celsius=result.lst_celsius,

        intensity_level=config.heat_intensity_level_from_lst(
        result.lst_celsius
        ),

        lower_threshold_celsius=(
          config.HEAT_INTENSITY_LOWER_THRESHOLD_CELSIUS
        ),

        higher_threshold_celsius=(
            config.HEAT_INTENSITY_HIGHER_THRESHOLD_CELSIUS
        ),

        scale_min_celsius=(
            config.HEAT_INTENSITY_SCALE_MIN_CELSIUS
        ),

        scale_max_celsius=(
            config.HEAT_INTENSITY_SCALE_MAX_CELSIUS
        ),

        model_version=result.calculation_version,
        source="observations",
        is_dummy=False,
        generated_at=datetime.now(timezone.utc),

        dataset_version=result.dataset_version,
        observation_date=result.observation_date,
        observation_count=result.observation_count,
        measured_count=result.measured_count,
        imputed_count=result.imputed_count,
    )


app.include_router(
    area_details_router,
    prefix="/v1",
)

app.include_router(router)

app.include_router(
    dataset_versions_router,
    prefix="/v1",
)

app.include_router(
    dataset_grid_points_router,
    prefix="/v1",
)

# Existing main router
app.include_router(router)

# Dataset Version API
app.include_router(
    dataset_versions_router,
    prefix="/v1",
)

# Dataset Grid Points API
app.include_router(
    dataset_grid_points_router,
    prefix="/v1",
)

# Dataset Observations API
app.include_router(
    dataset_observations_router,
    prefix="/v1",
)

app.include_router(
    hotspots_router,
    prefix="/v1",
)