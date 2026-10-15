-- Allow report-capable imaging services (such as ultrasound) on invoice item snapshots.
-- Additive constraint-only change. Does not modify existing invoice rows or totals.
begin;

alter table public.invoice_items
  drop constraint if exists invoice_items_service_type_check;

alter table public.invoice_items
  add constraint invoice_items_service_type_check
  check (service_type in ('lab_test', 'imaging_report', 'invoice_only'));

commit;
