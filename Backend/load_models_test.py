import joblib, traceback, sys, os
model1_path = r'D:\android studio\PBL3\UrbanHeat_AI\Backend\UrbanHeat_AI_Fixed_Package\UrbanHeat_AI_Fixed_Package\models\urbanheat_extratrees_lst_v1_fixed.joblib'
model2_path = r'D:\android studio\PBL3\UrbanHeat_AI\Backend\UrbanHeat_AI_Fixed_Package\UrbanHeat_AI_Fixed_Package\models\urbanheat_spatial_anomaly_hgb_v1_fixed.joblib'
for p in [model1_path, model2_path]:
    try:
        mdl = joblib.load(p)
        print('Loaded', p, 'type:', type(mdl))
        if isinstance(mdl, dict):
            print('Keys:', list(mdl.keys()))
    except Exception as e:
        print('Error loading', p, ':', e)
        traceback.print_exc()
