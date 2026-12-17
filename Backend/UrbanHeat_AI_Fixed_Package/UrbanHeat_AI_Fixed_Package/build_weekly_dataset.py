"""Rebuild the aligned weekly Model 2 feature table from the daily CHIRPS/lunisolar source.

Usage:
  python build_weekly_dataset.py UrbanHeat_AI_v4_CHIRPS_Lunisolar.csv output.csv [Model1_weekly.csv]

Weeks are Monday-Sunday. LST labels are actual-only and require >=2 non-imputed days.
"""
import sys
import numpy as np
import pandas as pd

raw_path, output_path = sys.argv[1], sys.argv[2]
model1_path = sys.argv[3] if len(sys.argv) > 3 else None
df = pd.read_csv(raw_path, parse_dates=["observation_date"])
required = {
    "observation_date", "point_id", "longitude", "latitude", "lst_celsius",
    "is_imputed", "ndvi", "ndbi", "T2M_MAX", "ALLSKY_SFC_SW_DWN", "RH2M",
    "chirps_precip", "precip_lag_3d", "precip_lag_7d",
    "days_from_cny", "cny_sin", "cny_cos", "lunar_day",
    "ndvi_imputed", "ndbi_imputed"
}
missing = required - set(df.columns)
if missing:
    raise ValueError(f"Missing required columns: {sorted(missing)}")

df["week_start"] = df["observation_date"] - pd.to_timedelta(
    df["observation_date"].dt.weekday, unit="D"
)
df["is_real"] = pd.to_numeric(df["is_imputed"], errors="coerce").eq(0)
g = df.groupby(["point_id", "week_start"], sort=True)
weekly = g.agg(
    n_days=("observation_date", "nunique"),
    n_real_days=("is_real", "sum"),
    lst_weekly_all=("lst_celsius", "mean"),
    lst_weekly_real=("lst_celsius", lambda s: s[df.loc[s.index, "is_real"]].mean()),
    longitude=("longitude", "first"), latitude=("latitude", "first"),
    ndvi=("ndvi", "mean"), ndbi=("ndbi", "mean"),
    T2M_MAX=("T2M_MAX", "mean"),
    ALLSKY_SFC_SW_DWN=("ALLSKY_SFC_SW_DWN", "mean"),
    RH2M=("RH2M", "mean"),
    chirps_precip=("chirps_precip", "sum"),
    precip_lag_3d=("precip_lag_3d", "mean"),
    precip_lag_7d=("precip_lag_7d", "mean"),
    days_from_cny=("days_from_cny", "mean"),
    cny_sin=("cny_sin", "mean"), cny_cos=("cny_cos", "mean"),
    lunar_day=("lunar_day", "mean"),
    ndvi_imputed_share=("ndvi_imputed", "mean"),
    ndbi_imputed_share=("ndbi_imputed", "mean"),
).reset_index()
weekly.loc[weekly["n_real_days"] < 2, "lst_weekly_real"] = np.nan
weekly["is_full_week"] = weekly["n_days"].eq(7)
weekly["day_of_year"] = weekly["week_start"].dt.dayofyear
weekly["doy_sin"] = np.sin(2 * np.pi * weekly["day_of_year"] / 365.25)
weekly["doy_cos"] = np.cos(2 * np.pi * weekly["day_of_year"] / 365.25)
weekly["ndvi_ndbi_diff"] = weekly["ndvi"] - weekly["ndbi"]
weekly["ndvi_x_ndbi"] = weekly["ndvi"] * weekly["ndbi"]
weekly["rad_rh_ratio"] = weekly["ALLSKY_SFC_SW_DWN"] / weekly["RH2M"].replace(0, np.nan)
weekly["target_anomaly"] = weekly["lst_weekly_real"] - weekly.groupby("week_start")["lst_weekly_real"].transform("mean")
weekly["label_valid"] = weekly["lst_weekly_real"].notna()
weekly["model_split"] = "outside_common_window"
train_mask = (weekly.week_start >= "2025-03-03") & (weekly.week_start <= "2026-04-27") & weekly.is_full_week & weekly.label_valid
test_mask = (weekly.week_start >= "2026-05-04") & (weekly.week_start <= "2026-09-28") & weekly.is_full_week & weekly.label_valid
weekly.loc[train_mask, "model_split"] = "train"
weekly.loc[test_mask, "model_split"] = "holdout"

if model1_path:
    m1 = pd.read_csv(model1_path, parse_dates=["week"])
    m1 = m1.rename(columns={"week": "week_start"})
    weekly = weekly.merge(m1[["point_id", "week_start", "aqua_share"]], on=["point_id", "week_start"], how="left")

weekly.to_csv(output_path, index=False)
print(f"Saved {output_path}: {weekly.shape}; points={weekly.point_id.nunique()}; weeks={weekly.week_start.nunique()}")
