-- =====================================================
-- UrbanHeat_AI
-- v2 weekly LST predictions per grid point.
-- Companion table to weekly_lst_prediction (district level).
-- =====================================================

CREATE TABLE IF NOT EXISTS public.weekly_lst_prediction_point (
    point_id integer NOT NULL,
    kecamatan text NOT NULL,
    week_start date NOT NULL,
    latitude double precision NOT NULL,
    longitude double precision NOT NULL,
    predicted_lst_c numeric(6,4) NOT NULL,
    model_version text NOT NULL DEFAULT 'v2',
    CONSTRAINT weekly_lst_prediction_point_pkey
        PRIMARY KEY (point_id, week_start)
);

CREATE INDEX IF NOT EXISTS weekly_lst_prediction_point_week_idx
    ON public.weekly_lst_prediction_point (week_start);

ALTER TABLE public.weekly_lst_prediction_point ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Public can read weekly LST point predictions"
ON public.weekly_lst_prediction_point
FOR SELECT
TO anon, authenticated
USING (true);

GRANT SELECT ON TABLE public.weekly_lst_prediction_point
TO anon, authenticated;

COMMENT ON TABLE public.weekly_lst_prediction_point IS
'v2 weekly LST predictions per grid point (116 points), Monday-based week_start.';
