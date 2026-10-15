-- Add six ultrasound services as invoice-only catalog items.
-- Safe to rerun. Does not alter existing invoice items or historical invoices.
begin;

insert into public.test_catalog
  (user_id, code, name, category, service_type, department, price, specimen, active)
select
  u.id,
  v.code,
  v.name,
  'Invoice-only',
  'invoice_only',
  'xray_invoice',
  v.price,
  null,
  true
from public.user_profiles u
cross join (values
  ('USG-WA-MALE', 'USG of W/A Male', 600::numeric),
  ('USG-WA-FEMALE', 'USG of W/A Female', 600::numeric),
  ('USG-BOTH-BREAST-AXILLA', 'USG of Both Breast with Axilla', 1000::numeric),
  ('USG-PREGNANCY-PROFILE', 'USG of Pregnancy Profile', 600::numeric),
  ('USG-WA-PVR', 'USG of W/A with PVR', 800::numeric),
  ('USG-WA-SCROTUM', 'USG of W/A with Scrotum', 1000::numeric)
) as v(code, name, price)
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
