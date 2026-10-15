-- Add CXR as invoice-only and ultrasound as report-capable imaging services for active admin accounts.
-- Re-runnable; existing invoice item snapshots and historical totals are not changed.
-- Additional USG services can be added later by extending this VALUES list or a new migration.
begin;

insert into public.test_catalog
  (user_id, code, name, category, service_type, department, price, specimen, active)
select
  u.id,
  v.code,
  v.name,
  case when v.code = 'CXR-PA' then 'Invoice-only' else 'Ultrasound' end,
  case when v.code = 'CXR-PA' then 'invoice_only' else 'imaging_report' end,
  v.department,
  v.price,
  null,
  true
from public.user_profiles u
cross join (values
  ('CXR-PA', 'X-Ray Chest P/A View (CXR)', 'xray_invoice', 500::numeric),
  ('USG-WA-MALE', 'USG of W/A Male', 'ultrasound', 600::numeric),
  ('USG-WA-FEMALE', 'USG of W/A Female', 'ultrasound', 600::numeric),
  ('USG-BOTH-BREAST-AXILLA', 'USG of Both Breast with Axilla', 'ultrasound', 1000::numeric),
  ('USG-PREGNANCY-PROFILE', 'USG of Pregnancy Profile', 'ultrasound', 600::numeric),
  ('USG-WA-PVR', 'USG of W/A with PVR', 'ultrasound', 800::numeric),
  ('USG-WA-SCROTUM', 'USG of W/A with Scrotum', 'ultrasound', 1000::numeric)
) as v(code, name, department, price)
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
