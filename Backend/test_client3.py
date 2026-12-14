import sys, pathlib, traceback
sys.path.insert(0, str(pathlib.Path('Backend').resolve()))
from fastapi.testclient import TestClient
from api.app import app
client = TestClient(app)
try:
    resp = client.get('/health')
    print('Status:', resp.status_code)
    print('JSON:', resp.json())
except Exception as e:
    print('Error during request')
    traceback.print_exc()
