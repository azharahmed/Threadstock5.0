import argparse
import concurrent.futures
import pathlib
import subprocess

ROOT = pathlib.Path(__file__).resolve().parents[1]
DATABASE = 'threadstock_returns_test_20261007'
CONTAINER = 'supabase_db_pause'


def sql(text):
    result = subprocess.run(
        ['docker', 'exec', '-i', CONTAINER, 'psql', '-X', '-q', '-v', 'ON_ERROR_STOP=1', '-U', 'postgres', '-d', DATABASE],
        input=text, text=True, encoding='utf-8', capture_output=True,
    )
    if result.returncode:
        raise RuntimeError(result.stderr + result.stdout)
    return (result.stdout + result.stderr).strip()


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--setup', action='store_true')
    parser.add_argument('--test', action='store_true')
    args = parser.parse_args()
    if args.setup:
        schema = subprocess.run(
            ['docker', 'exec', CONTAINER, 'pg_dump', '-U', 'postgres', '-d', 'postgres', '--schema-only', '--no-owner', '--no-privileges', '--schema=auth', '--schema=storage'],
            check=True, capture_output=True, text=True, encoding='utf-8',
        ).stdout
        print(sql('create schema if not exists extensions; create extension if not exists pgcrypto with schema extensions;'))
        print(sql(schema.replace('CREATE SCHEMA auth;', 'CREATE SCHEMA IF NOT EXISTS auth;').replace('CREATE SCHEMA storage;', 'CREATE SCHEMA IF NOT EXISTS storage;')))
        for migration in sorted((ROOT / 'supabase' / 'migrations').glob('*.sql')):
            print(f'Applying {migration.name}', flush=True)
            print(sql(migration.read_text(encoding='utf-8')))
    if args.test:
        print(sql((ROOT / 'supabase' / 'migrations' / '20261007210000_038_sale_returns_snapshot_repair.sql').read_text(encoding='utf-8')))
        print(sql((ROOT / 'test' / 'sql' / 'test_sale_returns.sql').read_text(encoding='utf-8')))
        with concurrent.futures.ThreadPoolExecutor(max_workers=2) as executor:
            results = list(executor.map(sql, [
                "select return_test.concurrent_return(1);",
                "select return_test.concurrent_return(2);",
            ]))
        print('Concurrent returns:', results)
        print(sql('select return_test.verify_concurrency();'))


if __name__ == '__main__':
    main()
