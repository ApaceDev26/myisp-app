-- Prepared only. Run ONLY on owner-approved staging using an existing
-- authorized read-only database connection. Never the production project.
-- No financial functions are invoked. Do not export arbitrary function source:
-- an authorized reviewer should compare deployed bodies privately.
begin read only;
set local statement_timeout = '15s';
select to_regclass('supabase_migrations.schema_migrations') as migration_catalog;
-- If absent/inaccessible, stop and mark migration history BLOCKED.
select version, name from supabase_migrations.schema_migrations order by version;
select n.nspname, p.proname, pg_get_function_identity_arguments(p.oid) as identity,
       pg_get_function_arguments(p.oid) as defaults,
       pg_get_function_result(p.oid) as result, p.provolatile, p.prosecdef,
       p.proconfig, p.proacl, pg_get_userbyid(p.proowner) as owner
from pg_proc p join pg_namespace n on n.oid=p.pronamespace
where n.nspname='public' and p.proname in (
 'tenant_finance_context','tenant_finance_accounts','tenant_finance_account_save',
 'tenant_finance_settings','tenant_income_categories','tenant_income_category_save',
 'tenant_income_list','tenant_income_save','tenant_income_void','tenant_expense_approve',
 'tenant_pnl_report','tenant_reports_overview','tenant_collection_report_page')
order by p.proname, identity;
rollback;
