from fastapi.testclient import TestClient

from app.main import app

client = TestClient(app)
VALID = {"latitude": -7.9797, "longitude": 112.6304, "date": "2026-11-12"}


def test_health():
    r = client.get("/health")
    assert r.status_code == 200 and r.json()["status"] == "ok"


def test_predict_ok_and_shape():
    r = client.post("/v1/predict", json=VALID)
    assert r.status_code == 200
    body = r.json()
    assert body["risk_level"] in {"LOW", "MODERATE", "ELEVATED", "HIGH"}
    assert sum(f["percentage"] for f in body["factors"]) == 100
    # base + kontribusi = prediksi (sifat SHAP)
    total = body["base_value_celsius"] + sum(f["contribution_celsius"] for f in body["factors"])
    assert abs(total - body["predicted_lst_celsius"]) < 0.05


def test_predict_is_consistent():
    a = client.post("/v1/predict", json=VALID).json()
    b = client.post("/v1/predict", json=VALID).json()
    assert a["predicted_lst_celsius"] == b["predicted_lst_celsius"]


def test_out_of_study_area():
    r = client.post("/v1/predict", json={**VALID, "latitude": -6.2, "longitude": 106.8})
    assert r.status_code == 422 and r.json()["error"]["code"] == "OUT_OF_STUDY_AREA"


def test_invalid_input():
    r = client.post("/v1/predict", json={**VALID, "latitude": "abc"})
    assert r.status_code == 422 and r.json()["error"]["code"] == "INVALID_INPUT"


def test_missing_field():
    r = client.post("/v1/predict", json={"latitude": -7.98})
    assert r.status_code == 422


def test_hotspots_and_area():

    from app.api.dependencies import get_hotspots_use_case
    from app.domain.entities.hotspot import HotspotCandidate

    class FakeHotspotsUseCase:

        def execute(self, limit=3):

            candidates = [
                HotspotCandidate(
                    point_id=1,
                    latitude=-7.9797,
                    longitude=112.6304,
                    lst_celsius=35.5,
                    ndvi=0.25,
                    ndbi=0.65,
                ),
                HotspotCandidate(
                    point_id=2,
                    latitude=-7.9370,
                    longitude=112.6520,
                    lst_celsius=34.5,
                    ndvi=0.30,
                    ndbi=0.60,
                ),
                HotspotCandidate(
                    point_id=3,
                    latitude=-7.9460,
                    longitude=112.6150,
                    lst_celsius=33.5,
                    ndvi=0.35,
                    ndbi=0.55,
                ),
            ]

            return candidates[:limit]

    app.dependency_overrides[
        get_hotspots_use_case
    ] = lambda: FakeHotspotsUseCase()

    try:
        response = client.get("/v1/hotspots")
    finally:
        app.dependency_overrides.pop(
            get_hotspots_use_case,
            None,
        )

    assert response.status_code == 200

    body = response.json()

    assert len(body["hotspots"]) == 3
    assert body["is_dummy"] is False

    assert body["hotspots"][0]["rank"] == 1
    assert body["hotspots"][0]["grid_id"] == "1"
    assert body["hotspots"][0]["temp_celsius"] == 35.5
    assert body["hotspots"][0]["risk_level"] == "HIGH"

    area_response = client.get("/v1/areas/XX-000")

    assert area_response.status_code == 404
    assert area_response.json()["error"]["code"] == "AREA_NOT_FOUND"


MITIGATION_FIELDS = {"category", "title", "target", "impact", "description", "badge", "details",
                     "category_code", "related_feature"}


def test_mitigation_matches_flutter_entity():
    # Cari beberapa lokasi sampai ada saran mitigasi, lalu cek field-nya lengkap.
    seen = 0
    for i in range(30):
        body = client.post("/v1/predict", json={**VALID, "latitude": -7.95 - i * 0.002}).json()
        for m in body["mitigations"]:
            assert set(m) == MITIGATION_FIELDS
            seen += 1
    assert seen > 0


def test_dimensions_present():

    # Test dimensions from Prediction API.
    body = client.post(
        "/v1/predict",
        json=VALID
    ).json()

    assert len(body["dimensions"]) == 4

    assert set(body["dimensions"][0]) == {
        "title",
        "subtitle",
        "badge",
        "description",
    }

def test_heat_intensity_summary_uses_observation_data():

    from datetime import date

    from app.api.dependencies import (
        get_heat_intensity_summary_use_case,
    )

    from app.domain.entities.citywide_heat_intensity import (
        CitywideHeatIntensity,
    )

    class FakeHeatIntensityUseCase:

        def execute(self):

            return CitywideHeatIntensity(
                lst_celsius=29.13,
                dataset_version=(
                    "training_v3_multiyear_2021_2026"
                ),
                observation_date=date(2026, 10, 9),
                observation_count=116,
                measured_count=104,
                imputed_count=12,
                calculation_version="observation-mean-v1",
            )

    app.dependency_overrides[
        get_heat_intensity_summary_use_case
    ] = lambda: FakeHeatIntensityUseCase()

    try:
        response = client.get(
            "/v1/heat-intensity/summary"
        )
    finally:
        app.dependency_overrides.pop(
            get_heat_intensity_summary_use_case,
            None,
        )

    assert response.status_code == 200

    body = response.json()

    assert body["scope"] == "CITY_WIDE"
    assert body["area_name"] == "Kota Malang"

    assert body["lst_celsius"] == 29.13
    assert body["intensity_level"] == "MODERATE"

    assert body["source"] == "observations"
    assert body["is_dummy"] is False

    assert body["dataset_version"] == (
        "training_v3_multiyear_2021_2026"
    )

    assert body["observation_date"] == "2026-10-09"
    assert body["observation_count"] == 116
    assert body["measured_count"] == 104
    assert body["imputed_count"] == 12


def test_heat_intensity_threshold_boundaries():

    from app.config import heat_intensity_level_from_lst

    assert heat_intensity_level_from_lst(27.99) == "LOWER"
    assert heat_intensity_level_from_lst(28.0) == "MODERATE"

    assert heat_intensity_level_from_lst(34.0) == "MODERATE"
    assert heat_intensity_level_from_lst(34.01) == "HIGHER"

def test_area_detail_uses_observation_data():

    from datetime import date

    from app.api.dependencies import get_area_detail_use_case

    from app.domain.entities.area_observation_detail import (
        AreaObservationDetail,
    )

    class FakeAreaDetailUseCase:

        def execute(self, point_id: int):

            if point_id != 65:
                return None

            return AreaObservationDetail(
                point_id=65,
                latitude=-7.947627236008303,
                longitude=112.63700433886105,

                observation_date=date(2026, 10, 9),
                dataset_version=(
                    "training_v3_multiyear_2021_2026"
                ),

                lst_celsius=30.85,
                ndvi=0.35,
                ndbi=0.45,

                t2m_max=28.5,
                allsky_sfc_sw_dwn=4.75,
                rh2m=85.0,

                is_imputed=False,
                imputation_method="asli",
                expected_error_c=0.0,

                satellite_source="Terra",
                sat_aqua=False,
                sat_terra=True,
            )

    app.dependency_overrides[
        get_area_detail_use_case
    ] = lambda: FakeAreaDetailUseCase()

    try:
        response = client.get("/v1/areas/65")

        invalid_response = client.get(
            "/v1/areas/MC-204"
        )

        missing_response = client.get(
            "/v1/areas/999"
        )

    finally:
        app.dependency_overrides.pop(
            get_area_detail_use_case,
            None,
        )

    # Valid grid point.
    assert response.status_code == 200

    body = response.json()

    assert body["grid_id"] == "65"
    assert body["is_dummy"] is False
    assert body["source"] == "observations"

    assert body["dataset_version"] == (
        "training_v3_multiyear_2021_2026"
    )

    assert body["observation_date"] == "2026-10-09"

    # Actual observation indicators.
    assert len(body["indicators"]) == 8

    assert body["indicators"][0]["value"] == "30.85"
    assert body["indicators"][1]["value"] == "0.350"
    assert body["indicators"][2]["value"] == "0.450"

    # Descriptive dimensions.
    assert len(body["dimensions"]) == 2

    assert body["dimensions"][0]["title"] == (
        "Vegetation Density"
    )

    assert body["dimensions"][1]["title"] == (
        "Built-up Surface"
    )

    # No model explanation available yet.
    assert body["factors"] == []
    assert body["mitigations"] == []
    assert body["explanation_available"] is False

    # Legacy grid ID must no longer be accepted.
    assert invalid_response.status_code == 404

    # Unknown point ID.
    assert missing_response.status_code == 404