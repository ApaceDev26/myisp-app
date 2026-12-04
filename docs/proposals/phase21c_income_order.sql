-- NON-EXECUTED PROPOSAL ONLY. Not an installed migration.
-- Requires separate backend repository and migration authorization.
-- Both page selection and JSON aggregation use the same unique tie-breaker.
create or replace function public.tenant_income_list(
  p_from timestamp with time zone default null,
  p_to timestamp with time zone default null,
  p_category_id uuid default null,
  p_method text default null,
  p_account_id uuid default null,
  p_status text default 'all',
  p_search text default null,
  p_limit integer default 20,
  p_offset integer default 0
) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare
  v_tenant uuid; v_from timestamptz; v_to timestamptz; v_category uuid;
  v_account uuid; v_method text; v_status text; v_search text;
  v_limit integer; v_offset integer; v_total integer := 0; v_rows jsonb;
begin
  v_tenant := app_private.require_expenses('income.view');
  v_from := case when p_from is null or p_from >= coalesce(p_to, p_from) then null else p_from end;
  v_to := case when p_to is null or p_to <= coalesce(p_from, p_to) then null else p_to end;
  v_category := p_category_id;
  v_account := p_account_id;
  v_method := case when p_method in ('cash','bkash','nagad','rocket','bank','card')
                   then p_method end;
  v_status := case when p_status in ('active','void') then p_status else 'all' end;
  v_search := nullif(btrim(coalesce(p_search, '')), '');
  if v_search is not null then
    if length(v_search) > 100 then v_search := left(v_search, 100); end if;
    v_search := '%' || replace(replace(replace(lower(v_search), '\', '\\'), '%', '\%'), '_', '\_') || '%';
  end if;
  v_limit := coalesce(p_limit, 20);
  if v_limit < 1 then v_limit := 1; end if;
  if v_limit > 100 then v_limit := 100; end if;
  v_offset := coalesce(p_offset, 0);
  if v_offset < 0 then v_offset := 0; end if;

  select count(*)::int into v_total
  from public.incomes i
  where i.tenant_id = v_tenant
    and (v_from is null or i.received_at >= v_from)
    and (v_to is null or i.received_at < v_to)
    and (v_category is null or i.category_id = v_category)
    and (v_account is null or i.account_id = v_account)
    and (v_method is null or i.method = v_method)
    and (v_status = 'all' or i.status = v_status)
    and (v_search is null
         or lower(i.description) like v_search escape '\'
         or coalesce(lower(i.reference), '') like v_search escape '\'
         or coalesce(lower(i.note), '') like v_search escape '\');

  select coalesce(jsonb_agg(x order by x.received_at desc, x.created_at desc, x.id desc), '[]'::jsonb)
    into v_rows
  from (
    select i.id, i.category_id, coalesce(c.name, '') as category,
           i.account_id, coalesce(a.name, '') as account,
           i.amount, i.method, i.received_at, i.description, i.reference, i.note,
           i.status, i.voided_at, i.posted_at, i.created_by,
           coalesce(cr.name, '') as created_by_name, i.created_at, i.updated_at
    from public.incomes i
    left join public.income_categories c
      on c.id = i.category_id and c.tenant_id = i.tenant_id
    left join public.finance_accounts a
      on a.id = i.account_id and a.tenant_id = i.tenant_id
    left join public.admin_users cr
      on cr.id = i.created_by and cr.tenant_id = i.tenant_id
    where i.tenant_id = v_tenant
      and (v_from is null or i.received_at >= v_from)
      and (v_to is null or i.received_at < v_to)
      and (v_category is null or i.category_id = v_category)
      and (v_account is null or i.account_id = v_account)
      and (v_method is null or i.method = v_method)
      and (v_status = 'all' or i.status = v_status)
      and (v_search is null
           or lower(i.description) like v_search escape '\'
           or coalesce(lower(i.reference), '') like v_search escape '\'
           or coalesce(lower(i.note), '') like v_search escape '\')
    order by i.received_at desc, i.created_at desc, i.id desc
    limit v_limit offset v_offset
  ) x;

  return jsonb_build_object('ok', true, 'rows', v_rows, 'total', v_total,
                            'offset', v_offset, 'limit', v_limit);
end;$$;
