import sys, pathlib
sys.path.insert(0, str(pathlib.Path('Backend').resolve()))
from fastapi.testclient import TestClient
from api.app import app
client = TestClient(app)
resp = client.get('/health')
print('Status:', resp.status_code)
print(resp.json())
