-- =====================================================
-- UrbanHeat_AI
-- Weekly model archive tables read by Backend/api.
--
-- Both tables were originally created and populated outside this
-- repository (Supabase Dashboard / SQL Editor / ML pipeline), so a
-- clean database built from migrations alone could not run the API.
-- Column lists follow Backend/api/repositories/supabase.py and the
-- feature lists stored in the fixed model bundles.
--
-- The backend reads these tables only with the service-role key;
-- predictions are computed on request and are not stored here.
-- =====================================================

CREATE TABLE IF NOT EXISTS public.urban_heat_ml_weekly_model1_v1_fixed (
    point_id integer NOT NULL,
    week date NOT NULL,
    latitude double precision,
    longitude double precision,
    ndvi double precision,
    ndbi double precision,
    aqua_share double precision,
    doy_sin double precision,
    doy_cos double precision,
    lst_weekly_real double precision,
    CONSTRAINT urban_heat_ml_weekly_model1_v1_fixed_pkey
        PRIMARY KEY (point_id, week)
);

CREATE INDEX IF NOT EXISTS urban_heat_ml_weekly_model1_v1_fixed_week_idx
    ON public.urban_heat_ml_weekly_model1_v1_fixed (week);

CREATE TABLE IF NOT EXISTS public.urban_heat_ml_weekly_model2_v1_fixed (
    point_id integer NOT NULL,
    week_start date NOT NULL,
    latitude double precision,
    longitude double precision,
    ndvi double precision,
    ndbi double precision,
    ndvi_ndbi_diff double precision,
    ndvi_x_ndbi double precision,
    "T2M_MAX" double precision,
    "ALLSKY_SFC_SW_DWN" double precision,
    "RH2M" double precision,
    rad_rh_ratio double precision,
    chirps_precip double precision,
    precip_lag_3d double precision,
    precip_lag_7d double precision,
    days_from_cny double precision,
    cny_sin double precision,
    cny_cos double precision,
    lunar_day double precision,
    day_of_year double precision,
    doy_sin double precision,
    doy_cos double precision,
    ndvi_imputed_share double precision,
    ndbi_imputed_share double precision,
    label_valid boolean,
    is_full_week boolean,
    CONSTRAINT urban_heat_ml_weekly_model2_v1_fixed_pkey
        PRIMARY KEY (point_id, week_start)
);

CREATE INDEX IF NOT EXISTS urban_heat_ml_weekly_model2_v1_fixed_week_idx
    ON public.urban_heat_ml_weekly_model2_v1_fixed (week_start);

-- Internal datasets: same restriction pattern as the other internal tables.
ALTER TABLE public.urban_heat_ml_weekly_model1_v1_fixed ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.urban_heat_ml_weekly_model2_v1_fixed ENABLE ROW LEVEL SECURITY;

REVOKE ALL PRIVILEGES
ON TABLE public.urban_heat_ml_weekly_model1_v1_fixed,
         public.urban_heat_ml_weekly_model2_v1_fixed
FROM PUBLIC, anon, authenticated;

COMMENT ON TABLE public.urban_heat_ml_weekly_model1_v1_fixed IS
'Weekly feature archive for Model 1 (absolute weekly LST), Monday-based week. Populated outside the app; read-only for Backend/api.';
COMMENT ON TABLE public.urban_heat_ml_weekly_model2_v1_fixed IS
'Weekly feature archive for Model 2 (spatial anomaly), Monday-based week_start. Populated outside the app; read-only for Backend/api.';
