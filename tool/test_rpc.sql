BEGIN;
SELECT set_config('request.jwt.claim.sub', 'b5859677-b28c-4154-8f10-444b2232770c', true);
SELECT public.get_sales_reporting_summary('{"business_id": "11111111-1111-1111-1111-111111111111"}'::jsonb);
SELECT public.get_sales_overview_metrics('{"business_id": "11111111-1111-1111-1111-111111111111"}'::jsonb);
COMMIT;
