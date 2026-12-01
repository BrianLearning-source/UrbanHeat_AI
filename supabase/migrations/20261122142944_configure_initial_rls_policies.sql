-- =====================================================
-- UrbanHeat_AI: Initial RLS Policies
-- =====================================================

-- 1. Historical climate pilot
-- Allow authenticated users to read historical data.

REVOKE ALL PRIVILEGES
ON TABLE public.malang_climate_pilot
FROM anon, authenticated;

GRANT SELECT
ON TABLE public.malang_climate_pilot
TO authenticated;

CREATE POLICY "Authenticated users can read climate pilot data"
ON public.malang_climate_pilot
FOR SELECT
TO authenticated
USING (true);


-- 2. Restrict direct client access to internal datasets.

REVOKE ALL PRIVILEGES
ON TABLE public.urban_heat_data,
         public.urban_heat_dataset_versions,
         public.urban_heat_grid_points,
         public.urban_heat_observations
FROM anon, authenticated;