import sys, pathlib, importlib, json
sys.path.insert(0, str(pathlib.Path('Backend').resolve()))
try:
    mod = importlib.import_module('api.app')
    print('Import success')
except Exception as e:
    print('Import failed:', e)
