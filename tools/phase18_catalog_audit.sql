-- Run only through an already-authorized database connection/SQL editor.
-- Catalog reads only: no impersonation, RPC execution, schema or data writes.
begin read only;
set local statement_timeout = '15s';

with expected(name) as (values
  ('tenant_finance_context'), ('tenant_finance_accounts'),
  ('tenant_finance_account_save'), ('tenant_finance_settings'),
  ('tenant_income_categories'), ('tenant_income_category_save'),
  ('tenant_income_list'), ('tenant_income_save'), ('tenant_income_void'),
  ('tenant_expense_approve'), ('tenant_pnl_report'),
  ('tenant_reports_overview'), ('tenant_collection_report_page')
)
select e.name, p.oid is not null as present,
       pg_get_function_arguments(p.oid) as arguments_with_defaults,
       pg_get_function_result(p.oid) as result_type,
       p.provolatile, p.prosecdef, p.proconfig,
       has_function_privilege('anon', p.oid, 'EXECUTE') as anon_execute,
       has_function_privilege('authenticated', p.oid, 'EXECUTE') as authenticated_execute
from expected e
left join pg_proc p on p.proname=e.name and p.pronamespace='public'::regnamespace
order by e.name, p.oid;

select c.relname, c.relrowsecurity, c.relforcerowsecurity,
       has_table_privilege('anon', c.oid, 'SELECT') as anon_select,
       has_table_privilege('authenticated', c.oid, 'SELECT') as authenticated_select,
       has_table_privilege('authenticated', c.oid, 'INSERT,UPDATE,DELETE') as authenticated_write
from pg_class c
where c.relnamespace='public'::regnamespace
  and c.relname in ('finance_accounts','account_entries','income_categories','incomes','expenses');

select tablename, policyname, permissive, roles, cmd, qual, with_check
from pg_policies
where schemaname='public'
  and tablename in ('finance_accounts','account_entries','income_categories','incomes','expenses')
order by tablename, policyname;
rollback;
