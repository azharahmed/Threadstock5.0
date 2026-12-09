import subprocess
import json
import os

target_biz = 'd0000000-0000-0000-0000-000000000008'

sql = f'''
SELECT json_build_object(
    'businesses_count', (SELECT count(*) FROM public.businesses WHERE id = '{target_biz}'),
    'locations_count', (SELECT count(*) FROM public.locations WHERE business_id = '{target_biz}'),
    'roles_count', (SELECT count(*) FROM public.roles WHERE business_id = '{target_biz}'),
    'role_permissions_total', (
        SELECT count(*) FROM public.role_permissions rp 
        JOIN public.roles r ON r.id = rp.role_id 
        WHERE r.business_id = '{target_biz}'
    ),
    'role_permissions_breakdown', (
        SELECT json_object_agg(r.name, cnt)
        FROM (
            SELECT r.name, count(*) AS cnt
            FROM public.role_permissions rp
            JOIN public.roles r ON r.id = rp.role_id
            WHERE r.business_id = '{target_biz}'
            GROUP BY r.name
        ) r
    ),
    'role_locations_count', (
        SELECT count(*) FROM public.role_locations rl
        JOIN public.roles r ON r.id = rl.role_id
        WHERE r.business_id = '{target_biz}'
    ),
    'memberships_count', (SELECT count(*) FROM public.memberships WHERE business_id = '{target_biz}'),
    'team_members_count', (SELECT count(*) FROM public.team_members WHERE business_id = '{target_biz}'),
    'brands_count', (SELECT count(*) FROM public.brands WHERE business_id = '{target_biz}'),
    'categories_count', (SELECT count(*) FROM public.categories WHERE business_id = '{target_biz}'),
    'products_count', (SELECT count(*) FROM public.products WHERE business_id = '{target_biz}'),
    'product_variants_count', (
        SELECT count(*) FROM public.product_variants pv
        JOIN public.products p ON p.id = pv.product_id
        WHERE p.business_id = '{target_biz}'
    ),
    'inventory_balances', (
        SELECT json_agg(
            json_build_object(
                'id', id,
                'location_id', location_id,
                'variant_id', variant_id,
                'available_qty', available_qty,
                'committed_qty', committed_qty,
                'damaged_qty', damaged_qty,
                'version', version
            ) ORDER BY variant_id
        ) FROM public.inventory_balances WHERE business_id = '{target_biz}'
    ),
    'stock_counts_count', (SELECT count(*) FROM public.stock_counts WHERE business_id = '{target_biz}'),
    'inventory_ledger_count', (SELECT count(*) FROM public.inventory_ledger WHERE business_id = '{target_biz}')
)::text;
'''

res = subprocess.run([
    'docker', 'exec', '-i', 'supabase_db_threadstock',
    'psql', '-U', 'postgres', '-d', 'postgres', '-t', '-A', '-c', sql
], capture_output=True, text=True, check=True)

data = json.loads(res.stdout.strip())
attempt3_dir = r'd:\Threadstock5.0\execution_evidence\stock_counts\stage2_attempt3'
with open(os.path.join(attempt3_dir, 'post_setup_budget_verification.json'), 'w', encoding='utf-8') as f:
    json.dump(data, f, indent=2)

print('Post-setup budget verification:')
print(json.dumps(data, indent=2))

# Budget assertions
assert data['businesses_count'] == 1, 'Expected 1 business'
assert data['locations_count'] == 2, 'Expected 2 locations'
assert data['roles_count'] == 4, 'Expected 4 roles'
assert data['role_permissions_total'] == 54, 'Expected 54 role_permissions'
assert data['role_permissions_breakdown']['Owner'] == 21, 'Expected Owner to have 21 permissions'
assert data['role_permissions_breakdown']['Store Manager'] == 19, 'Expected Store Manager to have 19 permissions'
assert data['role_permissions_breakdown']['Inventory Staff'] == 8, 'Expected Inventory Staff to have 8 permissions'
assert data['role_permissions_breakdown']['Cashier'] == 6, 'Expected Cashier to have 6 permissions'
assert data['role_locations_count'] == 1, 'Expected 1 role_locations row'
assert data['memberships_count'] == 3, 'Expected 3 memberships'
assert data['team_members_count'] == 3, 'Expected 3 team_members'
assert data['brands_count'] == 1, 'Expected 1 brand'
assert data['categories_count'] == 1, 'Expected 1 category'
assert data['products_count'] == 2, 'Expected 2 products'
assert data['product_variants_count'] == 2, 'Expected 2 product variants'
assert len(data['inventory_balances']) == 2, 'Expected 2 inventory balances'
assert data['inventory_balances'][0]['available_qty'] == 25 and data['inventory_balances'][0]['version'] == 1
assert data['inventory_balances'][1]['available_qty'] == 10 and data['inventory_balances'][1]['version'] == 1
assert data['stock_counts_count'] == 0, 'Expected 0 initial stock counts'
assert data['inventory_ledger_count'] == 0, 'Expected 0 initial inventory ledger rows'

print('\nALL PROVISIONED FIXTURES MATCH THE REVIEWED BUDGET PERFECTLY (INCLUDING 54 ROLE_PERMISSIONS ROWS)!')
