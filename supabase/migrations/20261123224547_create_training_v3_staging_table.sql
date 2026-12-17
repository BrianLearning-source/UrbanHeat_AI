-- =====================================================
-- UrbanHeat_AI
-- Staging table for training dataset v3
-- =====================================================

CREATE TABLE public.urban_heat_training_staging_v3 (
    observation_date date,
    point_id integer,
    longitude numeric(18,15),
    latitude numeric(18,15),

    lst_celsius double precision,
    is_imputed smallint,
    imputation_method text,
    expected_error_c double precision,
    satellite_source text,

    composite_start date,
    composite_completed_at date,
    composite_age_days double precision,

    ndvi double precision,
    ndbi double precision,

    sat_aqua smallint,
    sat_terra smallint,

    "T2M_MAX" double precision,
    "ALLSKY_SFC_SW_DWN" double precision,
    "RH2M" double precision,

    ndvi_imputed smallint,
    ndbi_imputed smallint
);

-- Protect the staging table from direct client access.
ALTER TABLE public.urban_heat_training_staging_v3
ENABLE ROW LEVEL SECURITY;

REVOKE ALL PRIVILEGES
ON TABLE public.urban_heat_training_staging_v3
FROM PUBLIC, anon, authenticated;

COMMENT ON TABLE public.urban_heat_training_staging_v3 IS
'Temporary staging table for UrbanHeat_AI multi-year training dataset v3.';