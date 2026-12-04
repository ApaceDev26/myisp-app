-- PREPARED ONLY; not executed. First independently verify project ref
-- fcwiqwrwftgssifrkibk, organization Apace DEV and Tokyo through authorized
-- management access. SQL current_database() is NOT project identity proof.
-- Use an existing authorized read-only catalog connection. No SET ROLE,
-- impersonation, application RPC invocation, DDL or data mutation.
-- Stop on permission/missing-relation errors; do not grant yourself access.
begin read only;
set local statement_timeout = '15s';
set local lock_timeout = '2s';
select current_setting('transaction_read_only') as read_only;

select version, name from supabase_migrations.schema_migrations order by version;

with expected(name) as (values
 ('tenant_finance_context'), ('tenant_finance_accounts'),
 ('tenant_finance_account_save'), ('tenant_finance_settings'),
 ('tenant_income_categories'), ('tenant_income_category_save'),
 ('tenant_income_list'), ('tenant_income_save'), ('tenant_income_void'),
 ('tenant_expense_approve'), ('tenant_pnl_report'),
 ('tenant_reports_overview'), ('tenant_collection_report_page'),
 ('tenant_expense_save')
)
select e.name, p.oid is not null as present,
 pg_get_function_arguments(p.oid) as arguments_with_defaults,
 pg_get_function_result(p.oid) as result_type,
 p.provolatile, p.prosecdef, p.proconfig,
 pg_get_userbyid(p.proowner) as owner, p.proacl,
 has_function_privilege('anon', p.oid, 'EXECUTE') as anon_execute,
 has_function_privilege('authenticated', p.oid, 'EXECUTE') as authenticated_execute
from expected e left join pg_proc p on p.proname=e.name
 and p.pronamespace='public'::regnamespace
order by e.name, p.oid;

select n.nspname, c.relname, c.relrowsecurity, c.relforcerowsecurity,
 has_table_privilege('anon', c.oid, 'SELECT') as anon_select,
 has_table_privilege('authenticated', c.oid, 'SELECT') as authenticated_select,
 has_table_privilege('authenticated', c.oid, 'INSERT') as authenticated_insert,
 has_table_privilege('authenticated', c.oid, 'UPDATE') as authenticated_update,
 has_table_privilege('authenticated', c.oid, 'DELETE') as authenticated_delete
from pg_class c join pg_namespace n on n.oid=c.relnamespace
where n.nspname='public' and c.relkind in ('r','p')
 and c.relname in ('tenants','tenant_memberships','finance_accounts',
 'account_entries','income_categories','incomes','expenses','finance_requests',
 'customers','bills','payments') order by c.relname;

select schemaname, tablename, policyname, permissive, roles, cmd, qual, with_check
from pg_policies where schemaname='public'
 and tablename in ('tenants','tenant_memberships','finance_accounts',
 'account_entries','income_categories','incomes','expenses','finance_requests',
 'customers','bills','payments') order by tablename, policyname;

select table_name, column_name, data_type, numeric_precision, numeric_scale
from information_schema.columns where table_schema='public'
 and table_name in ('finance_accounts','account_entries','incomes','expenses','bills','payments')
 and data_type in ('numeric','bigint') order by table_name, ordinal_position;
rollback;

-- Separately, after catalog confirms these are ordinary tables and authorized
-- access covers row counts, run bounded aggregate-only SELECTs in BEGIN READ
-- ONLY / ROLLBACK with the same timeouts. First inventory auth.users, tenants,
-- tenant_memberships, customers, bills, payments, expenses, incomes,
-- finance_accounts and account_entries; record absent vs inaccessible distinctly.
-- Example only (choose an existing authorized table):
-- SELECT count(*) AS row_count FROM auth.users;
-- Never export emails, names, tokens, financial values or row bodies.
-- Nonzero counts do not identify synthetic vs real records. Owner classification
-- is still required. RLS-filtered zero is not proof the database is empty.
-- Review deployed function bodies/helper chains privately before any read RPC;
-- do NOT call login_throttle (its check path writes), saves, approvals or voids.
