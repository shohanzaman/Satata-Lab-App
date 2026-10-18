-- READ-ONLY preflight: verify invoice-time reagent deduction is installed before any migration is run.
-- Run in Supabase SQL Editor. This script does not modify data or schema.

-- 1) Confirm required inventory tables and columns exist.
select table_name, column_name, data_type
from information_schema.columns
where table_schema='public'
  and table_name in ('reagents','reagent_batches','reagent_test_recipes','reagent_invoice_consumptions','reagent_stock_movements','invoice_items','lab_results','lab_report_values')
order by table_name, ordinal_position;

-- 2) Confirm active invoice-item triggers and any remaining result-entry stock triggers.
select c.relname as table_name, t.tgname as trigger_name,
       pg_get_triggerdef(t.oid) as trigger_definition,
       p.proname as function_name
from pg_trigger t
join pg_class c on c.oid=t.tgrelid
join pg_proc p on p.oid=t.tgfoid
join pg_namespace n on n.oid=c.relnamespace
where not t.tgisinternal
  and n.nspname='public'
  and c.relname in ('invoice_items','lab_results','lab_report_values')
  and (t.tgname ilike '%reagent%' or t.tgname ilike '%consumable%' or p.proname ilike '%reagent%' or p.proname ilike '%consumable%')
order by c.relname, t.tgname;

-- 3) Confirm invoice-time stock function includes configured recipe handling.
select p.proname, pg_get_functiondef(p.oid) as function_definition
from pg_proc p
join pg_namespace n on n.oid=p.pronamespace
where n.nspname='public'
  and p.proname in ('sync_invoice_item_reagent_stock','sync_invoice_consumable_stock','add_selected_invoice_consumables')
order by p.proname;

-- 4) Check for per-test recipes and their units. This is read-only.
select tc.name as test_name, tc.department as test_department,
       r.name as stock_item, r.department as stock_department,
       r.unit as stock_unit, rr.quantity_per_test, rr.active as recipe_active
from public.reagent_test_recipes rr
join public.test_catalog tc on tc.id=rr.test_id and tc.user_id=rr.user_id
join public.reagents r on r.id=rr.reagent_id and r.user_id=rr.user_id
order by tc.department, tc.name, r.name;
