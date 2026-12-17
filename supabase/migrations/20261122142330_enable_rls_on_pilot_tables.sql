-- Enable RLS on existing pilot tables

ALTER TABLE public.malang_climate_pilot
ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.urban_heat_data
ENABLE ROW LEVEL SECURITY;