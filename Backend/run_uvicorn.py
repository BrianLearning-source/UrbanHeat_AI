import sys, pathlib, uvicorn
# Ensure Backend directory is on sys.path
backend_path = pathlib.Path(__file__).resolve().parent
if str(backend_path) not in sys.path:
    sys.path.insert(0, str(backend_path))
uvicorn.run('api.app:app', host='127.0.0.1', port=8000, log_level='info')
