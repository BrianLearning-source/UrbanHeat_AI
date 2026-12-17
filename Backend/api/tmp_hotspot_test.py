import json
from fastapi.testclient import TestClient
from Backend.api.app import app
client = TestClient(app)
resp = client.get('/hotspots?week=2026-04-27')
print(json.dumps(resp.json()))
