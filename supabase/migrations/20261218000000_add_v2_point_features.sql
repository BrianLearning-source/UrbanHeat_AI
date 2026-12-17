-- =====================================================
-- UrbanHeat_AI
-- Add v2 input features to weekly point predictions so
-- Model 1 SHAP can be computed for v2 weeks too.
-- =====================================================

ALTER TABLE public.weekly_lst_prediction_point
    ADD COLUMN IF NOT EXISTS ndvi double precision,
    ADD COLUMN IF NOT EXISTS ndbi double precision;

COMMENT ON COLUMN public.weekly_lst_prediction_point.ndvi IS
'NDVI used for the v2 weekly prediction (MOD09A1 composite).';
COMMENT ON COLUMN public.weekly_lst_prediction_point.ndbi IS
'NDBI used for the v2 weekly prediction (MOD09A1 composite).';
