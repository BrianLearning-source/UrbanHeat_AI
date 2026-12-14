import sys, pathlib, json
backend_path = pathlib.Path(__file__).resolve().parent
if str(backend_path) not in sys.path:
    sys.path.insert(0, str(backend_path))
from api import app
print('Routes:', [r.path for r in app.routes])
