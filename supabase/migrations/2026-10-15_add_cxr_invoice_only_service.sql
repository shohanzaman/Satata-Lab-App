-- Add CXR as an invoice-only service for active admin accounts.
-- Re-runnable; existing invoice item snapshots and historical totals are not changed.
begin;

insert into public.test_catalog
  (user_id, code, name, category, service_type, department, price, specimen, active)
select
  u.id,
  'CXR-PA',
  'X-Ray Chest P/A View (CXR)',
  'Invoice-only',
  'invoice_only',
  'xray_invoice',
  500,
  null,
  true
from public.user_profiles u
where u.role = 'admin'
  and u.active = true
on conflict (user_id, code) do update
set name = excluded.name,
    category = excluded.category,
    service_type = excluded.service_type,
    department = excluded.department,
    price = excluded.price,
    active = true;

commit;
