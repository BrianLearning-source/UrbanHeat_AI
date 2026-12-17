import sys, pathlib, json
sys.path.insert(0, str(pathlib.Path('Backend').resolve()))
from fastapi.testclient import TestClient
from api.app import app
client = TestClient(app)
resp = client.get('/health')
with open('Backend/health_output.txt','w',encoding='utf-8') as f:
    f.write(f'Status: {resp.status_code}\n')
    f.write(json.dumps(resp.json(), indent=2))
