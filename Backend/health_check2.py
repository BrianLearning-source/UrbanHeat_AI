import sys, pathlib, json
sys.path.insert(0, str(pathlib.Path('Backend').resolve()))
from fastapi.testclient import TestClient
from api.app import app
client = TestClient(app)
resp = client.get('/health')
out = {
    'status_code': resp.status_code,
    'json': resp.json()
}
with open('Backend/health_check_result.json','w',encoding='utf-8') as f:
    json.dump(out, f, indent=2)
print('written')
