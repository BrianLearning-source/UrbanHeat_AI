import sys, pathlib
sys.path.insert(0, str(pathlib.Path('Backend').resolve()))
from api.app import app
print('Routes:', [r.path for r in app.routes])
