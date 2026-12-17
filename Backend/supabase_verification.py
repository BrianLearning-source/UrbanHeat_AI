import os, sys, json
import pandas as pd
from supabase import create_client
from dotenv import load_dotenv

load_dotenv()  # loads .env if present

url = os.getenv('SUPABASE_URL')
key = os.getenv('SUPABASE_KEY')
if not url or not key:
    print('Error: SUPABASE_URL or SUPABASE_KEY not set')
    sys.exit(1)

supabase = create_client(url, key)

# Helper to run raw SQL via RPC (requires a Supabase function `exec_sql` that returns rows)
def sql(query):
    resp = supabase.rpc('exec_sql', {'sql': query}).execute()
    if resp.error:
        print('SQL error:', resp.error.message)
        return []
    return resp.data

print('--- Pandas week alias test ---')
# Create a small DataFrame with known dates
rng = pd.date_range('2026-04-24', periods=7)  # Sun to Sat
df = pd.DataFrame({'date': rng})
df['W_MON'] = df['date'].dt.to_period('W-MON')
df['W_SUN'] = df['date'].dt.to_period('W-SUN')
print(df[['date','W_MON','W_SUN']])

# Check weekdays of distinct week_start values in integrated_weekly_dataset
print('\n--- week_start weekday check (non‑Monday rows) ---')
non_monday = sql("""
SELECT DISTINCT week_start, EXTRACT(ISODOW FROM week_start) AS dow
FROM integrated_weekly_dataset
WHERE EXTRACT(ISODOW FROM week_start) <> 1
""")
print('Non‑Monday week_start rows count:', len(non_monday))
if non_monday:
    print('Sample:', non_monday[:5])

# Duplicate checks (full count)
print('\n--- Duplicate key checks (full) ---')
# integrated_weekly_dataset
dup_int = sql("""
SELECT COUNT(*) AS dup_cnt FROM (
    SELECT point_id, week_start, COUNT(*)
    FROM integrated_weekly_dataset
    GROUP BY point_id, week_start
    HAVING COUNT(*) > 1
) sub;
""")
print('integrated_weekly_dataset duplicate count:', dup_int[0]['dup_cnt'] if dup_int else 'N/A')
# prediction_results
dup_pred = sql("""
SELECT COUNT(*) AS dup_cnt FROM (
    SELECT run_id, point_id, week_start, COUNT(*)
    FROM prediction_results
    GROUP BY run_id, point_id, week_start
    HAVING COUNT(*) > 1
) sub;
""")
print('prediction_results duplicate count:', dup_pred[0]['dup_cnt'] if dup_pred else 'N/A')

# RLS policies per relevant table
print('\n--- RLS policies ---')
policy_sql = """
SELECT rel.relname AS table_name, pol.policyname, pol.permissive, pol.cmd, pol.roles
FROM pg_policy pol
JOIN pg_class rel ON pol.polrelid = rel.oid
WHERE rel.relname IN ('integrated_weekly_dataset','model_1_source','observations','prediction_runs','prediction_results');
"""
policies = sql(policy_sql)
if policies:
    for p in policies:
        print(json.dumps(p))
else:
    print('No RLS policies found for the listed tables.')

# Table schemas and row counts
print('\n--- Table schemas & row counts ---')
for tbl in ['model_1_source','integrated_weekly_dataset','observations','prediction_runs','prediction_results']:
    cols = sql(f"SELECT column_name, data_type, is_nullable FROM information_schema.columns WHERE table_name = '{tbl}';")
    cnt = sql(f"SELECT COUNT(*) AS cnt FROM {tbl};")
    print(f'\nTable: {tbl}')
    print('Row count:', cnt[0]['cnt'] if cnt else 'N/A')
    print('Columns:')
    for c in cols:
        print('  ', c['column_name'], c['data_type'], 'nullable' if c['is_nullable']=='YES' else 'NOT NULL')

# Compare Supabase tables to CSV files in the package
print('\n--- CSV vs Supabase reconciliation ---')
import pathlib
pkg_path = pathlib.Path('Backend/UrbanHeat_AI_Fixed_Package/UrbanHeat_AI_Fixed_Package')
# Helper to load CSV and compute stats
def csv_stats(csv_path, key_cols):
    df = pd.read_csv(csv_path, parse_dates=True)
    stats = {}
    stats['rows'] = len(df)
    stats['columns'] = list(df.columns)
    stats['dtypes'] = dict(df.dtypes)
    stats['unique_keys'] = df.drop_duplicates(subset=key_cols).shape[0]
    if 'date' in df.columns:
        stats['date_range'] = (df['date'].min(), df['date'].max())
    if 'week_start' in df.columns:
        stats['week_start_range'] = (df['week_start'].min(), df['week_start'].max())
        stats['week_start_weekday'] = df['week_start'].apply(pd.Timestamp.weekday).unique().tolist()
    return stats

# Model 1 source CSV
m1_csv = pkg_path / 'datasets' / 'Model1_Weekly_Source.csv'
print('Model1 source CSV stats:')
print(csv_stats(m1_csv, ['point_id','date']))
# Integrated weekly CSV (aligned)
weekly_csv = pkg_path / 'datasets' / 'UrbanHeat_AI_Weekly_Aligned_Lunisolar_CHIRPS.csv'
print('Integrated weekly CSV stats:')
print(csv_stats(weekly_csv, ['point_id','week_start']))

# Note: No schema changes were performed.
