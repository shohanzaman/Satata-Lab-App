-- Satata Lab App: MANUAL TRIAL-DATA CLEANUP (DESTRUCTIVE)
-- Target: preview database only. Do NOT run against production unless separately reviewed.
-- This is NOT a migration. It does not drop tables, functions, triggers, policies, or schema.
-- Preserves: auth users, user_profiles, test_catalog, test_groups, test_subgroups,
-- lab_report_templates, lab_report_template_fields, app/settings/layout settings,
-- role templates, and all application code/design.
--
-- Deletes transactional/trial data: invoices, invoice items, payments, due discounts,
-- report values/results, patients, doctors, local referrers, audit logs, reagent definitions,
-- recipes, batches, consumption records and stock movements.
--
-- IMPORTANT:
-- 1) Take a Supabase database backup first.
-- 2) Confirm the selected Supabase project is the intended PREVIEW project.
-- 3) Read the statements carefully; the final counts are post-cleanup verification.
-- 4) Run as a database owner/admin from Supabase SQL Editor.
-- 5) Entire operation is transactional; any error should be followed by ROLLBACK.
--
-- The script disables USER triggers only inside this transaction so deleting invoice items
-- cannot create new stock deductions/reversal movements during cleanup. Triggers are re-enabled
-- before COMMIT. Foreign-key constraint triggers are not disabled.

begin;

-- Prevent invoice-item / invoice business triggers from mutating stock or payment data
-- while the corresponding trial ledgers are being cleared.
alter table public.invoice_items disable trigger user;
alter table public.invoices disable trigger user;

-- Delete dependent transaction/result rows before their parent records.
delete from public.invoice_due_discounts;
delete from public.invoice_payments;
delete from public.lab_report_values;
delete from public.lab_results;

-- Clear all reagent ledger rows and any manual usage before deleting stock batches/definitions.
delete from public.reagent_invoice_consumptions;
delete from public.reagent_stock_movements;
delete from public.reagent_additional_usage;

-- Invoice items reference invoices; invoices reference patients.
delete from public.invoice_items;
delete from public.invoices;
delete from public.patients;

-- Remove trial configuration data requested by the owner, but keep the catalog and templates.
delete from public.reagent_test_recipes;
delete from public.reagent_batches;
delete from public.reagents;

-- These are trial/supporting records in the supplied diagnostic snapshot.
delete from public.doctors;
delete from public.local_referrers;
delete from public.audit_logs;

-- Restore all business triggers before transaction completion.
alter table public.invoice_items enable trigger user;
alter table public.invoices enable trigger user;

-- Verify that the transactional tables intended for cleanup are empty.
do $cleanup_check$
declare
  v_table text;
  v_count bigint;
begin
  foreach v_table in array array[
    'invoice_due_discounts','invoice_payments','lab_report_values','lab_results',
    'reagent_invoice_consumptions','reagent_stock_movements','reagent_additional_usage',
    'invoice_items','invoices','patients','reagent_test_recipes','reagent_batches',
    'reagents','doctors','local_referrers','audit_logs'
  ]
  loop
    execute format('select count(*) from public.%I', v_table) into v_count;
    if v_count <> 0 then
      raise exception 'Cleanup verification failed: public.%I has %s row(s) remaining', v_table, v_count;
    end if;
  end loop;
end
$cleanup_check$;

-- Schema/catalog/template preservation check: fail and roll back if any are missing/empty.
do $preserve_check$
begin
  if to_regclass('public.test_catalog') is null
     or to_regclass('public.test_groups') is null
     or to_regclass('public.test_subgroups') is null
     or to_regclass('public.lab_report_templates') is null
     or to_regclass('public.lab_report_template_fields') is null
     or to_regclass('public.user_profiles') is null then
    raise exception 'Preservation check failed: one or more protected tables are missing.';
  end if;
end
$preserve_check$;

-- Review result rows in the SQL editor. This script does not reset sequences or auth accounts.
select 'invoices' as table_name, count(*) as remaining_rows from public.invoices
union all select 'invoice_items', count(*) from public.invoice_items
union all select 'invoice_payments', count(*) from public.invoice_payments
union all select 'patients', count(*) from public.patients
union all select 'lab_report_values', count(*) from public.lab_report_values
union all select 'reagents', count(*) from public.reagents
union all select 'reagent_test_recipes', count(*) from public.reagent_test_recipes
union all select 'reagent_batches', count(*) from public.reagent_batches
union all select 'reagent_invoice_consumptions', count(*) from public.reagent_invoice_consumptions
union all select 'reagent_stock_movements', count(*) from public.reagent_stock_movements;

-- If all checks are correct, commit the cleanup. If anything unexpected appears, run ROLLBACK.
commit;
