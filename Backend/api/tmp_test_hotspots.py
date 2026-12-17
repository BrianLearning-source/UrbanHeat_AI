from fastapi.testclient import TestClient
from api.app import app
client = TestClient(app)
resp = client.get('/hotspots?week=2026-04-27')
print(resp.json())
