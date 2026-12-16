from types import SimpleNamespace

from fastapi.testclient import TestClient

from api.app import app
from api.dependencies import get_repository
from api.routes import health


class FakeRepository:
    def list_weeks(self, model, point_id=None):
        return []

    def fetch_observations(
        self,
        source_table="urban_heat_observations",
        limit=200,
        point_id=None,
        since=None,
    ):
        return [], False

    def fetch_point(self, point_id):
        return {
            "point_id": point_id,
            "latitude": -7.9388,
            "longitude": 112.5735,
        }


def test_health_route_is_public_without_auth_header(monkeypatch):
    monkeypatch.setattr(
        health,
        "settings",
        SimpleNamespace(has_credentials=False),
    )
    monkeypatch.setattr(
        health,
        "model_status",
        lambda: {"loaded": False, "model1": False, "model2": False},
    )

    response = TestClient(app).get("/health")

    assert response.status_code == 200
    assert response.json()["status"] == "ok"


def test_public_data_routes_do_not_require_auth_header():
    app.dependency_overrides[get_repository] = lambda: FakeRepository()
    try:
        client = TestClient(app)

        weeks = client.get("/weeks/available?model=both")
        observations = client.get(
            "/observations?source=urban_heat_observations&limit=1"
        )
        point = client.get("/points/1")

        assert weeks.status_code == 200
        assert observations.status_code == 200
        assert point.status_code == 200
    finally:
        app.dependency_overrides.clear()


def test_openapi_does_not_declare_authentication_for_public_routes():
    schema = app.openapi()

    assert "securitySchemes" not in schema.get("components", {})
