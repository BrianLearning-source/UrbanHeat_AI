import os, json, sys
from supabase import create_client

def main():
    url = os.getenv('SUPABASE_URL')
    key = os.getenv('SUPABASE_KEY')
    if not url or not key:
        print('Missing SUPABASE_URL or SUPABASE_KEY environment variables')
        sys.exit(1)
    supabase = create_client(url, key)
    # Helper to query raw SQL
    def query(sql):
        resp = supabase.rpc('exec_sql', {'sql': sql}).execute()
        if resp.error:
            print(f'Error executing SQL: {resp.error.message}')
            return []
        return resp.data
    # List tables in public schema
    tables = query("SELECT table_name FROM information_schema.tables WHERE table_schema='public';")
    print('Tables:', tables)
    for t in tables:
        name = t['table_name']
        print(f'\n--- Table: {name} ---')
        cols = query(f"SELECT column_name, data_type, is_nullable FROM information_schema.columns WHERE table_name = '{name}';")
        print('Columns:', cols)
        cnt = query(f'SELECT COUNT(*) as cnt FROM {name};')
        print('Row count:', cnt[0]['cnt'] if cnt else 'N/A')
        # Sample distinct point_id+week_start duplicate check if columns exist
        if any(c['column_name']=='point_id' for c in cols) and any(c['column_name']=='week_start' for c in cols):
            dup = query(f"SELECT point_id, week_start, COUNT(*) as c FROM {name} GROUP BY point_id, week_start HAVING COUNT(*)>1 LIMIT 5;")
            print('Duplicate point_id+week_start rows (up to 5):', dup)
        # Date coverage if date column exists
        if any(c['column_name']=='date' for c in cols):
            dates = query(f"SELECT MIN(date) as min_date, MAX(date) as max_date FROM {name};")
            print('Date range:', dates[0] if dates else 'N/A')
        # Null distribution sample for key columns
        for col in ['aqua_share','point_id','week_start']:
            if any(c['column_name']==col for c in cols):
                nulls = query(f"SELECT COUNT(*) as nulls FROM {name} WHERE {col} IS NULL;")
                print(f'Null count for {col}:', nulls[0]['nulls'] if nulls else 'N/A')
    # RLS policies listing (PostgreSQL pg_policy)
    policies = query("SELECT pol.relname as table_name, pol.policyname, pol.permissive, pol.cmd, pol.roles FROM pg_policy pol JOIN pg_class rel ON pol.polrelid = rel.oid;")
    print('\nRLS Policies:', policies)

if __name__ == '__main__':
    main()
